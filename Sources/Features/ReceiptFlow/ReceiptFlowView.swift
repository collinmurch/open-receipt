import SplitKit
import SwiftUI

struct ReceiptFlowView: View {
  @State private var model: ReceiptFlowModel
  @State private var motion: ReceiptBackgroundMotion
  @Environment(\.dismiss) private var dismiss
  @Environment(\.receiptLibraryRefresh) private var refreshLibrary
  @Environment(\.scenePhase) private var scenePhase
  private let recognitions: ReceiptRecognitionCenter

  init(input: ReceiptFlowInput, services: AppServices, recognitions: ReceiptRecognitionCenter) {
    self.recognitions = recognitions
    _model = State(
      initialValue: ReceiptFlowModel(input: input, services: services, recognitions: recognitions))
    _motion = State(initialValue: ReceiptBackgroundMotion(seed: input.id))
  }

  var body: some View {
    content
      .background { background }
      .environment(\.receiptBackgroundMotion, motion)
      .haptics(model.haptic)
      .task(id: model.workID) { await model.performWork() }
      .onChange(of: recognitions.recognition(for: model.receiptID) != nil) { _, isReading in
        if isReading { model.joinActiveRecognition() }
      }
      .onChange(of: scenePhase) { _, phase in
        guard phase != .active else { return }
        Task { await model.flush() }
      }
      .onDisappear {
        Task {
          await model.flush()
          refreshLibrary()
        }
      }
      .errorAlert(
        "Couldn’t Save Changes",
        message: Binding(
          get: { model.saveErrorDescription },
          set: { if $0 == nil { model.clearSaveError() } })
      ) {
        Button("Retry") {
          Task { await model.flush() }
        }
        if model.editor != nil {
          Button("Close Without Latest Changes", role: .destructive) {
            dismiss()
          }
        }
        Button("OK", role: .cancel) {}
      }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .creating, .loading, .storing:
      ReceiptFlowPlaceholder()

    case .preparingRead, .rescanning:
      ReceiptFlowPlaceholder(title: "Preparing Photos")

    case .recognizing(let recognition):
      ReceiptRecognitionView(recognition: recognition) {
        Task { await model.stopReadingAndEnterManually() }
      }

    case .reviewing(let editor):
      Group {
        if let adjustment = editor.draft.unconfirmedAdjustments.first {
          ReceiptAdjustmentQuestionView(
            editor: editor, adjustment: adjustment, pages: pagesEditor
          )
          .id(adjustment)
          .transition(.push(from: .trailing))
        } else {
          ReceiptReviewView(
            editor: editor,
            showsSampleNotice: recognitions.usesSampleData && !model.pages.isEmpty,
            pages: pagesEditor,
            startsInEditing: model.startsInEditing,
            onFlush: { await model.flush() }
          )
          .transition(.push(from: .trailing))
        }
      }
      .animation(.settle, value: editor.draft.unconfirmedAdjustments)
      .background {
        ReceiptAutosave(editor: editor, save: model.autosave)
      }

    case .failed(let failure):
      ReceiptFailureView(
        failure: failure,
        backgroundStyle: model.backgroundStyle,
        onRetry: model.retry,
        onEnterManually: { Task { await model.enterManually() } })
    }
  }

  /// One background behind every phase and page of the receipt, so switching between them only
  /// changes what sits on top of it.
  @ViewBuilder
  private var background: some View {
    if let style = model.backgroundStyle {
      ReceiptInkWashBackground(style: style)
    } else {
      Color(.systemGroupedBackground).ignoresSafeArea()
    }
  }

  private var pagesEditor: ReceiptPagesEditor {
    ReceiptPagesEditor(
      pages: model.pages,
      needsRescan: model.needsRescan,
      add: model.addPages,
      delete: model.deletePage,
      reorder: model.reorderPages,
      rescan: model.rescan)
  }
}

/// Saves the receipt shortly after each change. It is its own view so edits redraw only it, not
/// the receipt around it.
private struct ReceiptAutosave: View {
  let editor: ReceiptEditor
  let save: () async -> Void

  var body: some View {
    Color.clear
      .task(id: editor.draft) { await save() }
  }
}

/// Shown while the receipt loads, with a spinner only when loading is slow enough to notice.
private struct ReceiptFlowPlaceholder: View {
  var title: String?
  @State private var showsProgress = false

  var body: some View {
    VStack(spacing: 14) {
      if showsProgress {
        ProgressView()
        if let title {
          Text(title)
            .font(.headline)
            .foregroundStyle(.secondary)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .task {
      guard await Task.pause(for: .milliseconds(400)) else { return }
      withAnimation(.smooth) { showsProgress = true }
    }
  }
}

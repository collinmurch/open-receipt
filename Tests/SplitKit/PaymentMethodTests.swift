import Foundation
import Testing

@testable import SplitKit

struct PaymentMethodTests {
  @Test func contactDefaultOverridesGlobalDefault() {
    let methods = Person.PaymentMethods(
      defaultMethod: .cashApp,
      venmo: .init(username: "sam"),
      cashApp: .init(cashtag: "sam"))

    #expect(methods.destination(globalDefault: .venmo) == .cashApp(.init(cashtag: "sam")))
  }

  @Test func missingContactDefaultUsesGlobalDefault() {
    let methods = Person.PaymentMethods(
      venmo: .init(username: "sam"),
      cashApp: .init(cashtag: "sam"))

    #expect(methods.destination(globalDefault: .cashApp) == .cashApp(.init(cashtag: "sam")))
  }

  @Test func noneDisablesPaymentDestination() {
    let methods = Person.PaymentMethods(
      defaultMethod: PaymentMethod.none,
      venmo: .init(username: "sam"),
      cashApp: .init(cashtag: "sam"))

    #expect(methods.destination(globalDefault: .venmo) == nil)
  }

  @Test func selectedMethodWithoutDestinationIsUnavailable() {
    let methods = Person.PaymentMethods(defaultMethod: .iMessage)

    #expect(methods.destination(globalDefault: .venmo) == nil)
  }

  @Test func legacyPaymentMethodsDecodeWithoutNewFields() throws {
    let data = try #require(
      #"{"venmo":{"recipient":{"kind":"username","value":"sam"}}}"#.data(using: .utf8))

    let methods = try JSONDecoder().decode(Person.PaymentMethods.self, from: data)

    #expect(methods.defaultMethod == nil)
    #expect(methods.venmo?.recipient.value == "sam")
    #expect(methods.cashApp == nil)
    #expect(methods.iMessage == nil)
  }

  @Test func chosenMethodWithoutDetailsIsBlank() {
    let methods = Person.PaymentMethods(defaultMethod: .cashApp, venmo: .init(username: "sam"))

    #expect(methods.blankMethod == .cashApp)
  }

  @Test func chosenMethodWithDetailsIsNotBlank() {
    let methods = Person.PaymentMethods(defaultMethod: .cashApp, cashApp: .init(cashtag: "sam"))

    #expect(methods.blankMethod == nil)
  }

  @Test func globalDefaultIsNeverBlank() {
    #expect(Person.PaymentMethods().blankMethod == nil)
  }

  @Test func noMethodIsNeverBlank() {
    #expect(Person.PaymentMethods(defaultMethod: PaymentMethod.none).blankMethod == nil)
  }
}

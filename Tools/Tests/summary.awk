# Prints what a run of swift test or xcodebuild test found, then one total: each issue Swift
# Testing recorded, with its comment and the values its expectation saw, any error that stopped
# the build or the run, and crashes. Running no tests fails, since it means only= named a test
# that doesn't exist.
#
# Swift Testing starts its lines with symbols, ◇ ✔ ✘ ↳ under Xcode and SF Symbols under SwiftPM,
# so lines are told apart by their words, and the symbols are dropped.

# The compiler colors what it says, and links each diagnostic to its documentation.
{ gsub(/\033\[[0-9;]*m|\033]8;;[^\033]*\033\\/, "") }

# An issue's details follow it, one to a line.
issue && /^(↳|􀄵) / {
  sub(/^(↳|􀄵) +/, "    ")
  print
  next
}
{ issue = 0 }

/^[^ ]+ +Test .* recorded an issue/ {
  sub(/^[^ ]+ +/, "")
  print
  shown = issue = 1
  next
}

/^[^ ]+ +Test run with [0-9]+ tests? / {
  tests += $5
  ran = 1
  next
}

/^[^ ]+ +Test .* failed after / { failures++ }

# The app's own logging starts with a timestamp, and isn't the run's.
/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] / { next }

# An error in a macro's expansion, such as #expect's, is placed by the note that follows it.
/^macro expansion .*: error: / {
  expansion = $0
  sub(/^.*: error: /, "", expansion)
  next
}
expansion != "" && /expanded code originates here/ {
  sub(/^[^\/]*/, "")
  sub(/: note: .*/, ": error: " expansion)
  expansion = ""
}

# A diagnostic's indented lines quote the code it's about.
/^[^[:space:]].*(error: |Fatal error|crashed|unexpected exit)/ {
  if (!seen[$0]++) print
  shown = 1
}

END {
  if (ran) printf "Ran %d test%s, %d failed.\n", tests, (tests == 1 ? "" : "s"), failures
  if (tests == 0 && !shown) {
    print "No tests matched." > "/dev/stderr"
    exit 1
  }
}

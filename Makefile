# Codex Micro Panel — build/test entry points.
# The CLT toolchain keeps Testing's interop dylib off the default search path,
# hence the explicit -L/-rpath flags (full Xcode installs don't need them).

CLT_TESTLIB := /Library/Developer/CommandLineTools/Library/Developer/usr/lib
TEST_FLAGS := -Xlinker -L$(CLT_TESTLIB) -Xlinker -rpath -Xlinker $(CLT_TESTLIB)

.PHONY: build test lint app clean

build:
	swift build

test:
	swift test $(TEST_FLAGS)

lint:
	swiftlint --strict

app:
	scripts/make-app.sh release

clean:
	swift package clean

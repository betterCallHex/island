APP := build/Island.app
TESTING_PLUGINS := $(wildcard /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing)

.PHONY: app install test run clean

app:
	swift build -c release
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/island $(APP)/Contents/MacOS/island
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	codesign --force --sign - $(APP)

install: app
	rm -rf ~/Applications/Island.app
	mkdir -p ~/Applications ~/.local/bin
	cp -R $(APP) ~/Applications/Island.app
	ln -sf ~/Applications/Island.app/Contents/MacOS/island ~/.local/bin/island
	open -g ~/Applications/Island.app

run: app
	open -g $(APP)

test:
	swift test $(if $(TESTING_PLUGINS),-Xswiftc -plugin-path -Xswiftc $(TESTING_PLUGINS))

clean:
	rm -rf .build build

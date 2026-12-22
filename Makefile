PREFIX ?= /usr/local
SKILLS ?= $(HOME)/.claude/skills

.PHONY: build test install install-skill demo

build:
	swift build -c release

test:
	swift test

# Without Homebrew: make install, or make install PREFIX=$$HOME/.local
install: build
	install -d "$(PREFIX)/bin"
	install "$$(swift build -c release --show-bin-path)/xcode-tools" "$(PREFIX)/bin/xcode-tools"

# Gives Claude Code the skill, for every project of this user.
install-skill:
	install -d "$(SKILLS)/xcode-tools"
	install -m 644 skills/xcode-tools/SKILL.md "$(SKILLS)/xcode-tools/SKILL.md"

# Draws assets/demo.gif again. The command runs on a made-up home folder, not on this Mac's data.
demo: build
	swift assets/demo.swift "$$(swift build -c release --show-bin-path)" assets/demo.gif

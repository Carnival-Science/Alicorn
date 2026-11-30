package main

import host "../sdl_gpu"
import "core:os"
import alicorn_emoji "alicorn:emoji"

main :: proc() {
	for argument in os.args {
		if argument == "--emoji-validation" {
			host.RunEmojiValidation(alicorn_emoji.load_twemoji_fallback)
			return
		}
	}
	for argument in os.args {
		if argument == "--presentation-validation" {
			host.RunPresentationBoundaryValidation()
			return
		}
	}
	for argument in os.args {
		if argument == "--dialog-fixture" {
			host.RunDialogFixture()
			return
		}
	}
	for argument in os.args {
		if argument == "--accessibility-virtualization" {
			host.RunSemanticVirtualizationFixture()
			return
		}
	}
	for argument in os.args {
		if argument == "--menu-fixture" {
			host.RunMenuFixture()
			return
		}
	}
	for argument in os.args {
		if argument == "--inspector" || argument == "--inspector-open" || argument == "--inspector-fixture" {
			host.RunInspectorFixture()
			return
		}
	}
	host.RunFoundation()
}

.PHONY: generate test smoke

generate:
	xcodegen generate

test:
	swift test --package-path Packages/RightlyCore

smoke: generate
	xcodebuild -project Rightly.xcodeproj -scheme Rightly -configuration Debug \
		-destination 'generic/platform=macOS' -derivedDataPath .build/xcode \
		ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build

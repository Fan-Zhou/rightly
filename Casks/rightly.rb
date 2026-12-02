cask "rightly" do
  version "RELEASE_VERSION"
  sha256 "FINAL_DMG_SHA256"

  url "https://github.com/OWNER/REPO/releases/download/v#{version}/Rightly-#{version}.dmg"
  name "Rightly"
  desc "Customize the Finder context menu"
  homepage "https://github.com/OWNER/REPO"

  depends_on macos: ">= :sonoma"

  app "Rightly.app"

  uninstall launchctl: "HOST_BUNDLE_ID.action-helper",
            quit:      "HOST_BUNDLE_ID"

  zap trash: [
    "~/Library/Containers/HOST_BUNDLE_ID.finder-extension",
    "~/Library/Group Containers/APP_GROUP_ID",
    "~/Library/Preferences/HOST_BUNDLE_ID.plist",
  ]
end

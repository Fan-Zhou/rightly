cask "rightly" do
  version "0.2.2"
  sha256 "fc563b43f9146ac26c2c7201663fbf80a495e3c229efe9c314c9e288f747c625"

  url "https://github.com/Fan-Zhou/rightly/releases/download/v#{version}/Rightly-#{version}.dmg"
  name "Rightly"
  desc "Lightweight, zero-overhead Finder right-click context menu utility"
  homepage "https://github.com/Fan-Zhou/rightly"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Rightly.app"

  uninstall launchctl: "com.example.rightly.action-helper",
            quit:      "com.example.rightly"

  zap trash: [
    "~/Library/Containers/com.example.rightly.finder-extension",
    "~/Library/Group Containers/group.example.rightly",
    "~/Library/Preferences/com.example.rightly.plist",
  ]
end

cask "carddock" do
  version "__VERSION__"
  sha256 "__SHA256__"

  url "https://github.com/__REPO__/releases/download/v#{version}/CardDock-#{version}-macos.dmg"
  name "CardDock"
  desc "Menu-bar macOS SD card importer with smart trip clustering, EXIF clock sync, and verified copies"
  homepage "https://github.com/__REPO__"

  depends_on macos: ">= :sonoma"

  app "CardDock.app"

  zap trash: [
    "~/Library/Application Support/CardDock",
  ]
end

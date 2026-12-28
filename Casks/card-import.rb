cask "card-import" do
  version "__VERSION__"
  sha256 "__SHA256__"

  url "https://github.com/__REPO__/releases/download/v#{version}/CardImport-#{version}-macos.dmg"
  name "Card Import"
  desc "Menu-bar macOS SD card importer with smart trip clustering, EXIF clock sync, and verified copies"
  homepage "https://github.com/__REPO__"

  depends_on macos: ">= :sonoma"

  app "CardImport.app"

  zap trash: [
    "~/Library/Application Support/CardImport",
  ]
end

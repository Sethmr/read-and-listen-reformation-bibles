import BackgroundAssets
import ExtensionFoundation
import StoreKit

/// The system runs this extension to download the narration packs while the app is closed
/// (docs/NARRATION_DOWNLOAD.md). Apple hosts the packs; nothing here makes a request of its own.
/// Every pack uses the on-demand policy, so the system downloads only what the app asked for
/// after the reader said yes; this keeps the system's default for each of them.
@main
struct NarrationDownloader: StoreDownloaderExtension {
    func shouldDownload(_ assetPack: AssetPack) -> Bool {
        true
    }
}

#if os(iOS) && canImport(CoreNFC)
import CoreNFC
import SwiftUI

/// NFC on iPhone with Core NFC: read a subscription from an admin's
/// Android phone (which acts as a tag) or from a sticker, and write
/// stickers. An iPhone cannot act as a tag itself: Apple keeps card
/// emulation to approved payment, access and transit apps.
final class NFCSession: NSObject, NFCNDEFReaderSessionDelegate {
    private var session: NFCNDEFReaderSession?
    private var cont: CheckedContinuation<String, Error>?
    private var writing: String?

    static var available: Bool { NFCNDEFReaderSession.readingAvailable }

    /// The link on the next tag held to the top of the iPhone.
    func read() async throws -> String {
        try await start(nil, prompt: L("把 iPhone 頂部貼近管理員的手機或 NFC 貼紙"))
    }

    /// Writes [link] to the next sticker.
    func write(_ link: String) async throws {
        _ = try await start(link, prompt: L("把 NFC 貼紙貼近 iPhone 頂部"))
    }

    private func start(_ link: String?, prompt: String) async throws -> String {
        guard Self.available else { throw BackendError(L("這部裝置不支援 NFC")) }
        return try await withCheckedThrowingContinuation { c in
            DispatchQueue.main.async {
                self.cont?.resume(throwing: BackendError(L("已取消"), code: "cancelled"))
                self.cont = c
                self.writing = link
                let s = NFCNDEFReaderSession(delegate: self, queue: .main, invalidateAfterFirstRead: false)
                s.alertMessage = prompt
                self.session = s
                s.begin()
            }
        }
    }

    private func finish(_ r: Result<String, Error>) {
        cont?.resume(with: r)
        cont = nil
    }

    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let code = (error as? NFCReaderError)?.code
        // The first read/write ends the session on purpose (the system
        // reports that as an error too); closing the sheet is a cancel.
        if code == .readerSessionInvalidationErrorUserCanceled || code == .readerSessionInvalidationErrorFirstNDEFTagRead {
            finish(.failure(BackendError(L("已取消"), code: "cancelled")))
        } else {
            finish(.failure(BackendError(error.localizedDescription)))
        }
        self.session = nil
    }

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        // Not used: readerSession(_:didDetect:) handles tags.
    }

    func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        guard let tag = tags.first else { return }
        if tags.count > 1 {
            session.alertMessage = L("同時找到多個 NFC，請只貼近一個")
            session.restartPolling()
            return
        }
        session.connect(to: tag) { error in
            if let error {
                self.retry(session, L("讀取失敗，請再貼近一次（\(error.localizedDescription)）"))
                return
            }
            tag.queryNDEFStatus { status, capacity, error in
                if let error {
                    self.retry(session, L("讀取失敗，請再貼近一次（\(error.localizedDescription)）"))
                    return
                }
                if let link = self.writing {
                    self.write(link, to: tag, status: status, capacity: capacity, session: session)
                } else {
                    self.read(tag, session: session)
                }
            }
        }
    }

    private func read(_ tag: NFCNDEFTag, session: NFCNDEFReaderSession) {
        tag.readNDEF { message, error in
            let link = message?.records
                .compactMap { $0.wellKnownTypeURIPayload()?.absoluteString }
                .first { $0.hasPrefix("vpnhub://") || $0.contains("/s/") }
            guard let link else {
                self.retry(session, error == nil ? L("這不是 VPN-HUB 的 NFC") : L("讀取失敗，請再貼近一次"))
                return
            }
            session.alertMessage = L("已讀取")
            session.invalidate()
            self.finish(.success(link))
        }
    }

    private func write(_ link: String, to tag: NFCNDEFTag, status: NFCNDEFStatus, capacity: Int, session: NFCNDEFReaderSession) {
        guard status == .readWrite else {
            retry(session, status == .readOnly ? L("這張 NFC 貼紙已鎖定，不能寫入") : L("這張 NFC 不支援寫入"))
            return
        }
        guard let url = URL(string: link), let record = NFCNDEFPayload.wellKnownTypeURIPayload(url: url) else {
            session.invalidate(errorMessage: L("連結不正確"))
            return
        }
        let message = NFCNDEFMessage(records: [record])
        guard message.length <= capacity else {
            retry(session, L("這張 NFC 貼紙容量太小（\(capacity) bytes），請用 NTAG215 或更大的貼紙"))
            return
        }
        tag.writeNDEF(message) { error in
            if let error {
                self.retry(session, L("寫入失敗，請再貼近一次（\(error.localizedDescription)）"))
                return
            }
            session.alertMessage = L("已寫入")
            session.invalidate()
            self.finish(.success(link))
        }
    }

    private func retry(_ session: NFCNDEFReaderSession, _ text: String) {
        session.alertMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { session.restartPolling() }
    }
}

/// What goes on a sticker: the https share link, which any phone opens
/// without the app open (the app, or its download); a self-signed panel's
/// page would warn about its certificate, so then the app link.
func stickerLink(appLink: String?, openUrl: String?) -> String? {
    guard let open = openUrl, !open.isEmpty else { return appLink }
    if let a = appLink, URLComponents(string: a)?.queryItems?.contains(where: { $0.name == "fp" }) == true { return a }
    return open
}
#endif

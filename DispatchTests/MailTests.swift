import GlassMail
import Security
import XCTest
@testable import DispatchMail

final class MailTests: XCTestCase {
    func testOutgoingMessage() {
        var account = Account()
        account.email = "ich@web.de"
        account.name = "Jürgen Müller"
        let attachment = MailAttachment(name: "a.txt", type: "text/plain", data: Data("x".utf8))
        let draft = Draft(to: "Max <max@web.de>; kein", cc: "b@c.de", subject: "Grüße", body: "Hallo", attachments: [attachment], reply: "<1@web.de>")
        let mail = outgoing(account: account, draft: draft)
        XCTAssertEqual(mail.to, ["max@web.de"])
        XCTAssertEqual(mail.recipients, ["max@web.de", "b@c.de"])
        let data = mimeMessage(mail)
        let headers = parseHeaders(data)
        XCTAssertEqual(decodeWords(headers["from"] ?? ""), "Jürgen Müller <ich@web.de>")
        XCTAssertEqual(decodeWords(headers["subject"] ?? ""), "Grüße")
        XCTAssertEqual(headers["in-reply-to"], "<1@web.de>")
        let content = parseMail(data)
        XCTAssertEqual(content.text, "Hallo")
        XCTAssertEqual(content.attachments.map(\.name), ["a.txt"])
    }

    func testSenderRules() {
        XCTAssertTrue(matches("*@web.de", "Max <max@WEB.de>"))
        XCTAssertTrue(matches("@web.de", "max@web.de"))
        XCTAssertTrue(matches("web.de", "max@web.de"))
        XCTAssertTrue(matches("max@web.de", "Max <max@web.de>"))
        XCTAssertFalse(matches("*@web.de", "max@notweb.de"))
        XCTAssertFalse(matches("max@web.de", "moritz@web.de"))
        XCTAssertFalse(matches("", "max@web.de"))
    }

    func testSenderDomain() {
        XCTAssertEqual(senderDomain("News <news@mail.shop.example.com>"), "example.com")
        XCTAssertEqual(senderDomain("a@service.bbc.co.uk"), "bbc.co.uk")
        XCTAssertEqual(senderDomain("max@web.de"), "web.de")
    }

    func testProviderFits() {
        var account = Account()
        account.imapHost = "imap.web.de"
        account.smtpHost = "smtp.web.de"
        account.smtpPort = 587
        XCTAssertTrue(defaultProviders[1].fits(account))
        XCTAssertFalse(defaultProviders[0].fits(account))
    }

    func testExpired() {
        let now = Date()
        func mail(_ uid: Int, _ age: Double, flagged: Bool = false) -> Mail {
            Mail(uid: uid, folder: "INBOX", from: "", to: "", cc: "", subject: "", date: now, seen: true, flagged: flagged, messageID: "", fetched: now.addingTimeInterval(-age * 86400))
        }
        let mails = [mail(1, 10), mail(2, 7), mail(3, 6.9), mail(4, 30, flagged: true)]
        XCTAssertEqual(expired(mails, days: 7, now: now).map(\.uid), [1, 2])
    }

    func testSearch() {
        var parser = Parser(Data("* SEARCH 3 5 8\r\n".utf8))
        let numbers = parser.responses()[0].dropFirst(2).compactMap { Int($0.string) }
        XCTAssertEqual(numbers, [3, 5, 8])
    }

    func testMailFromHeader() {
        let account = UUID()
        let fetched = Date(timeIntervalSince1970: 1000)
        let header = MailHeader(uid: 7, folder: "INBOX", from: "a@b.de", to: "c@d.de", cc: "", subject: "Hi", date: fetched, seen: true, flagged: false, messageID: "<x@b.de>")
        let result = mail(header, account: account, fetched: fetched)
        XCTAssertEqual(result.id, account.uuidString + "/INBOX/7")
        XCTAssertEqual(result.fetched, fetched)
        XCTAssertEqual(result.subject, "Hi")
        XCTAssertEqual(result.messageID, "<x@b.de>")
    }

    func testPasswordOfOldVersionIsRead() {
        let id = UUID()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "dispatch",
            kSecAttrAccount as String: id.uuidString,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: Data("geheim".utf8),
        ]
        XCTAssertEqual(SecItemAdd(query as CFDictionary, nil), errSecSuccess)
        defer { keychain.delete(id.uuidString) }
        XCTAssertEqual(loadPassword(for: id), "geheim")
    }
}

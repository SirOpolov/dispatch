import XCTest
@testable import DispatchMail
import GlassMail

final class MailTests: XCTestCase {
    func testEncodedWords() {
        XCTAssertEqual(decodeWords("=?UTF-8?Q?Gr=C3=BC=C3=9Fe?= aus Berlin"), "Grüße aus Berlin")
        XCTAssertEqual(decodeWords("=?utf-8?B?SGFsbG8=?= =?utf-8?B?IFdlbHQ=?="), "Hallo Welt")
        XCTAssertEqual(decodeWords("=?ISO-8859-1?Q?M=FCller?= <m@x.de>"), "Müller <m@x.de>")
    }

    func testHeaders() {
        let headers = parseHeaders(Data("From: Max <max@web.de>\r\nSubject: Ein langer\r\n Betreff\r\nDate: Fri, 14 Nov 2025 10:00:00 +0100\r\n".utf8))
        XCTAssertEqual(headers["subject"], "Ein langer Betreff")
        XCTAssertEqual(senderName(headers["from"] ?? ""), "Max")
        XCTAssertEqual(address(headers["from"] ?? ""), "max@web.de")
        XCTAssertNotNil(parseDate(headers["date"]))
    }

    func testMultipart() {
        let raw = """
        Content-Type: multipart/related; boundary="outer"\r
        \r
        --outer\r
        Content-Type: multipart/alternative; boundary=inner\r
        \r
        --inner\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        Sch=C3=B6ne Gr=\r
        =C3=BC=C3=9Fe\r
        --inner\r
        Content-Type: text/html; charset=utf-8\r
        Content-Transfer-Encoding: base64\r
        \r
        PHA+SGFsbG88L3A+PGltZyBzcmM9ImNpZDpsb2dvIj4=\r
        --inner--\r
        --outer\r
        Content-Type: image/png\r
        Content-ID: <logo>\r
        Content-Transfer-Encoding: base64\r
        \r
        iVBORw0KGgo=\r
        --outer\r
        Content-Type: application/pdf; name="Rechnung.pdf"\r
        Content-Disposition: attachment; filename="Rechnung.pdf"\r
        Content-Transfer-Encoding: base64\r
        \r
        JVBERi0=\r
        --outer--\r

        """
        let content = parseMail(Data(raw.utf8))
        XCTAssertEqual(content.text, "Schöne Grüße")
        XCTAssertEqual(content.html, "<p>Hallo</p><img src=\"cid:logo\">")
        XCTAssertEqual(content.attachments.map(\.name), ["Rechnung.pdf"])
        XCTAssertTrue(htmlDocument(content).contains("data:image/png;base64,iVBORw0KGgo="))
        XCTAssertEqual(stripHTML("<style>p{}</style><p>Hallo&nbsp;Welt</p>"), "Hallo Welt")
    }

    func testFetchResponse() {
        let response = Data("* 1 FETCH (UID 42 FLAGS (\\Seen) BODY[HEADER.FIELDS (FROM SUBJECT)] {17}\r\nSubject: Test\r\n\r\n)\r\n* 2 FETCH (FLAGS () UID 43 BODY[] \"x\")\r\n".utf8)
        let items = fetches(response)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0]["UID"]?.string, "42")
        XCTAssertTrue(isSeen(items[0]["FLAGS"]))
        XCTAssertEqual(parseHeaders(items[0]["BODY"]?.data ?? Data())["subject"], "Test")
        XCTAssertEqual(items[1]["UID"]?.string, "43")
        XCTAssertFalse(isSeen(items[1]["FLAGS"]))
    }

    func testFolderNames() {
        XCTAssertEqual(folderName("Gel&APY-scht"), "Gelöscht")
        XCTAssertEqual(folderName("INBOX.Entw&APw-rfe"), "Entwürfe")
        XCTAssertEqual(folderName("Tom &- Jerry"), "Tom & Jerry")
    }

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
}

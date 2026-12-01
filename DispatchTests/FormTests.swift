import XCTest
@testable import DispatchMail

final class FormTests: XCTestCase {
    func testServerErrors() {
        XCTAssertEqual(serverErrors(imapHost: "imap.web.de", imapPort: 993, smtpHost: "smtp.web.de", smtpPort: 587), [])
        XCTAssertEqual(serverErrors(imapHost: "", imapPort: 993, smtpHost: "smtp.web.de", smtpPort: 587).count, 1)
        XCTAssertEqual(serverErrors(imapHost: "imap web.de", imapPort: 0, smtpHost: "smtp.web.de", smtpPort: 70000).count, 3)
    }

    func testAccountErrors() {
        var account = Account()
        account.email = "ich@web.de"
        account.imapHost = "imap.web.de"
        account.smtpHost = "smtp.web.de"
        XCTAssertEqual(accountErrors(account, password: "geheim", editing: false), [])
        XCTAssertEqual(accountErrors(account, password: "", editing: true), [])
        XCTAssertEqual(accountErrors(account, password: "", editing: false).count, 1)
        for email in ["", "ich", "ich@web", "@web.de", "ich @web.de", "a@b@web.de"] {
            account.email = email
            XCTAssertEqual(accountErrors(account, password: "geheim", editing: false).count, 1, email)
        }
    }

    func testProviderErrors() {
        XCTAssertEqual(providerErrors(defaultProviders[0]), [])
        var provider = defaultProviders[0]
        provider.name = " "
        XCTAssertEqual(providerErrors(provider).count, 1)
    }

    func testRetentionErrors() {
        XCTAssertEqual(retentionErrors(1), [])
        XCTAssertEqual(retentionErrors(3650), [])
        XCTAssertEqual(retentionErrors(0).count, 1)
        XCTAssertEqual(retentionErrors(3651).count, 1)
    }
}

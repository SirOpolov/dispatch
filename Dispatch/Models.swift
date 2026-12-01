import Foundation
import GlassMail
import GlassUI

struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var email = ""
    var user = ""
    var imapHost = ""
    var imapPort = 993
    var smtpHost = ""
    var smtpPort = 465
    var spam: String?
    var trash: String?
    var sent: String?
    var folders: [String]?
    var retention: [String: Int]?

    var title: String {
        name.isEmpty ? email : name
    }

    func folder(_ filter: Filter) -> String? {
        switch filter {
        case .unread, .read, .all: "INBOX"
        case .folder(let name): name
        default: nil
        }
    }

    var login: String {
        user.isEmpty ? email : user
    }

    var otherFolders: [String] {
        (folders ?? []).filter { $0.uppercased() != "INBOX" && $0 != spam && $0 != trash }
    }

    var syncedFolders: [String] {
        ["INBOX"] + otherFolders + [spam, trash].compactMap { $0 }
    }

    func title(_ filter: Filter) -> String {
        switch filter {
        case .unread: tr("Unread")
        case .read: tr("Read")
        case .all: tr("All")
        case .favorites: tr("Favorites")
        case .verified: tr("Verified")
        case .shared: tr("All Emails")
        case .folder(let name):
            name == spam ? tr("Spam") : name == trash ? tr("Trash") : name == sent ? tr("Sent") : folderName(name)
        }
    }

    func icon(_ filter: Filter) -> String {
        switch filter {
        case .unread: return "envelope.badge"
        case .read: return "envelope.open"
        case .all: return "tray.full"
        case .favorites: return "star"
        case .verified: return "checkmark.seal"
        case .shared: return "tray.2"
        case .folder(let name):
            let lower = folderName(name).lowercased()
            if name == spam { return "xmark.bin" }
            if name == trash { return "trash" }
            if name == sent { return "paperplane" }
            if lower.contains("entw") || lower.contains("draft") { return "doc" }
            if lower.contains("archiv") { return "archivebox" }
            return "folder"
        }
    }
}

struct Provider: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var imapHost = ""
    var imapPort = 993
    var smtpHost = ""
    var smtpPort = 465

    func fits(_ account: Account) -> Bool {
        account.imapHost == imapHost && account.imapPort == imapPort && account.smtpHost == smtpHost && account.smtpPort == smtpPort
    }
}

let defaultProviders = [
    Provider(name: "Strato", imapHost: "imap.strato.de", imapPort: 993, smtpHost: "smtp.strato.de", smtpPort: 465),
    Provider(name: "WEB.DE", imapHost: "imap.web.de", imapPort: 993, smtpHost: "smtp.web.de", smtpPort: 587),
]

struct Mail: Codable, Identifiable, Hashable {
    let uid: Int
    let folder: String
    var from: String
    var to: String
    var cc: String
    var subject: String
    var date: Date
    var seen: Bool
    var flagged: Bool
    var messageID: String
    var account: UUID?
    var fetched: Date?

    var id: String {
        (account?.uuidString ?? "") + "/" + folder + "/" + String(uid)
    }

    var inbox: Bool {
        folder.uppercased() == "INBOX"
    }
}

enum Filter: Hashable {
    case unread, read, all, favorites, verified, shared
    case folder(String)
}

enum Destination: Equatable {
    case inbox, spam, trash
    case folder(String)
}

func expired(_ mails: [Mail], days: Int, now: Date) -> [Mail] {
    let limit = now.addingTimeInterval(-Double(days) * 86400)
    return mails.filter { !$0.flagged && ($0.fetched ?? now) <= limit }
}

func matches(_ rule: String, _ from: String) -> Bool {
    let sender = address(from).lowercased()
    var pattern = rule.trimmingCharacters(in: .whitespaces).lowercased()
    if pattern.hasPrefix("*") {
        pattern.removeFirst()
    }
    if pattern.isEmpty {
        return false
    }
    if pattern.hasPrefix("@") {
        return sender.hasSuffix(pattern)
    }
    if !pattern.contains("@") {
        return sender.hasSuffix("@" + pattern)
    }
    return sender == pattern
}

struct Draft: Identifiable, Hashable {
    let id = UUID()
    var account: UUID?
    var to = ""
    var cc = ""
    var subject = ""
    var body = ""
    var attachments: [MailAttachment] = []
    var reply = ""
}

/// The mail `account` sends for `draft`: sender name and address, the typed recipients, subject, text, attachments
/// and the message id it answers.
func outgoing(account: Account, draft: Draft) -> OutgoingMail {
    OutgoingMail(from: account.email, name: account.name, to: addresses(draft.to), cc: addresses(draft.cc), subject: draft.subject, body: draft.body, attachments: draft.attachments, inReplyTo: draft.reply)
}

/// Why the servers and ports of an account or provider cannot be used, empty when they can.
func serverErrors(imapHost: String, imapPort: Int, smtpHost: String, smtpPort: Int) -> [String] {
    let isHost = { (host: String) in !isBlank(host) && !host.contains(" ") }
    var errors: [String] = []
    if !isHost(imapHost) {
        errors.append(tr("Enter the IMAP server, like imap.example.com."))
    }
    if !(1...65535).contains(imapPort) {
        errors.append(tr("Enter an IMAP port from 1 to 65535."))
    }
    if !isHost(smtpHost) {
        errors.append(tr("Enter the SMTP server, like smtp.example.com."))
    }
    if !(1...65535).contains(smtpPort) {
        errors.append(tr("Enter an SMTP port from 1 to 65535."))
    }
    return errors
}

/// Why an account cannot be connected, empty when it can. A new account needs a password.
func accountErrors(_ account: Account, password: String, editing: Bool) -> [String] {
    let email = account.email.trimmingCharacters(in: .whitespaces)
    let parts = email.split(separator: "@", omittingEmptySubsequences: false)
    var errors: [String] = []
    if parts.count != 2 || parts[0].isEmpty || !parts[1].contains(".") || email.contains(" ") {
        errors.append(tr("Enter a valid email address."))
    }
    if !editing && password.isEmpty {
        errors.append(tr("Enter the password."))
    }
    return errors + serverErrors(imapHost: account.imapHost, imapPort: account.imapPort, smtpHost: account.smtpHost, smtpPort: account.smtpPort)
}

/// Why a provider cannot be saved, empty when it can.
func providerErrors(_ provider: Provider) -> [String] {
    (isBlank(provider.name) ? [tr("Enter a name.")] : []) + serverErrors(imapHost: provider.imapHost, imapPort: provider.imapPort, smtpHost: provider.smtpHost, smtpPort: provider.smtpPort)
}

/// Why a number of days for auto-delete cannot be used, empty when it can.
func retentionErrors(_ days: Int) -> [String] {
    (1...3650).contains(days) ? [] : [tr("Enter 1 to 3650 days.")]
}

/// The Keychain of Dispatch, with the password of every account under its id.
let keychain = Keychain(service: "dispatch")

/// The stored password of an account, empty when there is none.
func loadPassword(for id: UUID) -> String {
    keychain.string(for: id.uuidString) ?? ""
}

/// A received mail of `account` as Dispatch stores it, with the time it was fetched.
func mail(_ header: MailHeader, account: UUID, fetched: Date) -> Mail {
    Mail(uid: header.uid, folder: header.folder, from: header.from, to: header.to, cc: header.cc, subject: header.subject, date: header.date, seen: header.seen, flagged: header.flagged, messageID: header.messageID, account: account, fetched: fetched)
}

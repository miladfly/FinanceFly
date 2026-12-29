import Foundation

// The server's JSON, decoded with `.convertFromSnakeCase` (party_name -> partyName).

/// SQLite booleans arrive as 0/1 (or true/false).
struct Flag: Codable, Hashable {
    var on: Bool
    init(_ on: Bool) { self.on = on }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { on = false; return }
        if let b = try? c.decode(Bool.self) { on = b; return }
        on = (try c.decode(Double.self)) != 0
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(on ? 1 : 0)
    }
}

/// A number that may arrive as a JSON string (e.g. percents typed in a form).
struct Num: Codable, Hashable {
    var value: Double
    init(_ v: Double) { value = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = 0; return }
        if let d = try? c.decode(Double.self) { value = d; return }
        value = Double((try? c.decode(String.self)) ?? "") ?? 0
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

struct Ok: Decodable {
    var ok: Bool?
    var id: Int?
    var token: String?
    var created: Int?
    var archived: Bool?
    var deleted: Bool?
    var deactivated: Bool?
    var cancelled: Bool?
    var invoices: Int?
    var settlements: Int?
    var invoiceId: Int?
}

struct AuthStatus: Decodable {
    struct User: Decodable { var id: Int?; var username: String }
    var needsSetup: Bool
    var user: User?
    var businessName: String?
}

struct Settings: Codable, Equatable {
    var businessName: String?
    var currency: String?
    var phone: String?
    var address: String?
    var invoiceFooter: String?
    var economicCode: String?
    var logo: String?
    var bankInfo: String?
    var tagline: String?
    var email: String?
    var website: String?
}

struct Party: Decodable, Identifiable, Hashable {
    var id: Int
    var name: String
    var kind: String
    var contactPerson: String?
    var phone: String?
    var email: String?
    var address: String?
    var nationalId: String?
    var notes: String?
    var openingBalance: Double?
    var creditDays: Double?
    var archived: Flag?
    var balance: Double?
    var sold: Double?
    var bought: Double?
    var received: Double?
    var paid: Double?
    var activeContracts: Int?

    var isArchived: Bool { archived?.on == true }
    var isCustomer: Bool { kind != "supplier" }
    var isSupplier: Bool { kind != "customer" }
}

struct LedgerEntry: Decodable, Hashable {
    var type: String
    var id: Int?
    var kind: String?
    var date: String
    var number: String?
    var title: String
    var debit: Double
    var credit: Double
    var balance: Double
    var status: String?
    var method: String?
    var bounced: Bool?
    var reference: String?
}

struct PartyContract: Decodable, Hashable, Identifiable {
    var id: Int
    var title: String
    var amount: Double
    var billingDay: Int?
    var startDate: String?
    var active: Flag?
}

struct PartyDetail: Decodable {
    var party: Party
    var entries: [LedgerEntry]
    var contracts: [PartyContract]
    private enum Keys: String, CodingKey { case entries, contracts }
    init(from decoder: Decoder) throws {
        party = try Party(from: decoder)
        let c = try decoder.container(keyedBy: Keys.self)
        entries = try c.decode([LedgerEntry].self, forKey: .entries)
        contracts = try c.decode([PartyContract].self, forKey: .contracts)
    }
}

struct Partner: Decodable, Identifiable, Hashable {
    var id: Int
    var name: String
    var isSelf: Flag?
    var phone: String?
    var cardNumber: String?
    var notes: String?
    var color: String?
    var held: Double?
    var entitled: Double?
    var settledOut: Double?
    var settledIn: Double?
    var net: Double?
    var contracts: Int?

    var isMe: Bool { isSelf?.on == true }
}

struct Settlement: Decodable, Identifiable, Hashable {
    var id: Int
    var fromPartnerId: Int
    var toPartnerId: Int
    var amount: Double
    var date: String
    var notes: String?
    var fromName: String?
    var toName: String?
}

struct Share: Codable, Hashable {
    var partnerId: Num
    var percent: Num
    var name: String?
    var color: String?

    var pid: Int { Int(partnerId.value) }
}

struct RunningPeriod: Decodable, Hashable {
    var periodKey: String
    var date: String
}

struct Contract: Decodable, Identifiable, Hashable {
    var id: Int
    var partyId: Int
    var partyName: String?
    var title: String
    var amount: Double
    var intervalMonths: Int
    var billingDay: Int
    var startDate: String
    var endDate: String?
    var receiverPartnerId: Int?
    var active: Flag
    var notes: String?
    var shares: [Share]
    var receiverName: String?
    var outstanding: Double
    var unpaidCount: Int
    var invoicesCount: Int
    var paidTotal: Double
    var currentStatus: String?
    var nextDate: String?
    var nextPeriod: String?
    var running: RunningPeriod?
    var monthly: Double
}

struct LineItem: Decodable, Hashable {
    var id: Int?
    var description: String
    var quantity: Double
    var unitPrice: Double
    var unitCost: Double?
}

struct Applied: Decodable, Hashable {
    var invoiceId: Int?
    var number: String?
    var periodKey: String?
    var amount: Double
}

struct Payment: Decodable, Identifiable, Hashable {
    var id: Int
    var direction: String
    var partyId: Int
    var invoiceId: Int?
    var amount: Double
    var date: String
    var method: String?
    var reference: String?
    var partnerId: Int?
    var chequeNumber: String?
    var chequeBank: String?
    var chequeDueDate: String?
    var chequeStatus: String?
    var notes: String?
    var partyName: String?
    var invoiceNumber: String?
    var partnerName: String?
    var settlementsCount: Int?
    var applied: [Applied]?
    var allocated: Double?

    var isIn: Bool { direction == "in" }
    var bounced: Bool { method == "cheque" && chequeStatus == "bounced" }
}

struct Invoice: Decodable, Identifiable, Hashable {
    var id: Int
    var kind: String
    var number: String?
    var partyId: Int
    var partyName: String?
    var date: String
    var dueDate: String?
    var contractId: Int?
    var contractTitle: String?
    var periodKey: String?
    var subtotal: Double?
    var discount: Double?
    var taxPercent: Double?
    var total: Double
    var paid: Double?
    var remaining: Double?
    var status: String?
    var cancelled: Flag?
    var cost: Double?
    var notes: String?
    var receiverPartnerId: Int?
    var sharesJson: String?
    // detail only
    var items: [LineItem]?
    var party: Party?
    var payments: [Payment]?
    var shares: [Share]?
    var receiverName: String?
    // quotes
    var validUntil: String?
    var state: String?
    var invoiceId: Int?
    var invoiceNumber: String?
    var invoice: InvoiceRef?

    var isPurchase: Bool { kind == "purchase" }
    var isQuote: Bool { kind == "quote" }
    var isCancelled: Bool { cancelled?.on == true }
    var owed: Double { remaining ?? max(total - (paid ?? 0), 0) }

    /// The partner shares saved with a contract or service invoice.
    var savedShares: [Share] {
        guard let data = sharesJson?.data(using: .utf8) else { return [] }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return (try? d.decode([Share].self, from: data)) ?? []
    }
}

struct InvoiceRef: Decodable, Hashable {
    var id: Int
    var number: String?
}

struct Arrear: Decodable, Hashable {
    var invoiceId: Int
    var periodKey: String?
    var remaining: Double
}

struct ContractMonth: Decodable, Hashable, Identifiable {
    var contractId: Int
    var invoiceId: Int?
    var title: String
    var partyId: Int
    var partyName: String
    var date: String
    var periodKey: String
    var total: Double
    var paid: Double
    var status: String
    var receiver: String?
    var receiverId: Int?
    var intervalMonths: Int
    var arrears: [Arrear]
    var arrearsTotal: Double
    var payInvoiceId: Int?
    var payAmount: Double

    var id: Int { contractId }
}

struct OpenInvoice: Decodable, Hashable, Identifiable {
    var id: Int
    var kind: String
    var number: String?
    var partyId: Int
    var partyName: String?
    var date: String
    var dueDate: String?
    var periodKey: String?
    var total: Double
    var remaining: Double
    var status: String
}

struct ChartPoint: Decodable, Hashable {
    var key: String
    var jy: Int
    var jm: Int
    var inAmount: Double
    var out: Double
    private enum CodingKeys: String, CodingKey { case key, jy, jm, inAmount = "in", out }
}

/// A company's open amount on one kind of invoice.
struct PartyOwed: Decodable, Hashable, Identifiable {
    var id: Int
    var name: String?
    var balance: Double
    var count: Int
}

/// The contracts dashboard: contract bills only.
struct ContractFigures: Decodable {
    var receivable: Double
    var running: Int
    var monthly: Double
    var received: Double
    var myShare: Double
    var overdue: [OpenInvoice]
    var cheques: [Payment]
    /// in = received for contracts, out = my share of it
    var chart: [ChartPoint]
}

struct DashQuote: Decodable, Hashable, Identifiable {
    var id: Int
    var number: String?
    var partyId: Int
    var partyName: String?
    var date: String
    var validUntil: String?
    var total: Double
    var state: String
}

struct RecentInvoice: Decodable, Hashable, Identifiable {
    var id: Int
    var kind: String
    var number: String?
    var partyId: Int
    var partyName: String?
    var date: String
    var total: Double
    var status: String
}

/// The invoices dashboard: buying and selling only.
struct TradeFigures: Decodable {
    var sales: Double
    var collected: Double
    var purchases: Double
    var profit: Double
    var receivable: Double
    var payable: Double
    var overdue: [OpenInvoice]
    var payables: [OpenInvoice]
    var cheques: [Payment]
    /// in = sales, out = purchases
    var chart: [ChartPoint]
    var debtors: [PartyOwed]
    var creditors: [PartyOwed]
    var quotes: [DashQuote]
    var recent: [RecentInvoice]
}

/// Balances brought over from before the app; they belong to neither dashboard.
struct OpeningBalances: Decodable {
    var receivable: Double
    var payable: Double
}

struct Dashboard: Decodable {
    var period: String
    var today: String
    var contractMonth: [ContractMonth]
    var partners: [Partner]
    // nil when the server is older than this app
    var contracts: ContractFigures?
    var trade: TradeFigures?
    var opening: OpeningBalances?
}

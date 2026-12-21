import Foundation
import Testing
@testable import SayLedgerCore

/// 英文解析驗收案例。帳本用英文名稱建立（新使用者選英文介面時的預設資料）。
enum EnglishFixture {
    static let context = ParseContext(
        today: Fixture.today,
        calendar: Fixture.calendar,
        accountNames: DefaultNames.defaultAccounts(language: "en").map { DefaultNames.name($0, language: "en") },
        expenseCategories: DefaultNames.expenseCategories.map { DefaultNames.name($0, language: "en") },
        incomeCategories: DefaultNames.incomeCategories.map { DefaultNames.name($0, language: "en") }
    )

    static func parse(_ text: String) -> [ParseDraft] {
        RuleParser.parseSegments(text, context: context, language: .english)
    }

    static func single(_ text: String) -> ParseDraft {
        let drafts = parse(text)
        #expect(drafts.count == 1)
        return drafts[0]
    }
}

@Suite("英文解析")
struct EnglishParserTests {
    @Test("預設資料：英文帳戶與分類")
    func englishDefaults() {
        #expect(EnglishFixture.context.accountNames == ["Cash", "Bank account", "Credit card"])
        #expect(EnglishFixture.context.expenseCategories.first == "Food")
    }

    @Test("單一品項＋付款方式")
    func singleItemWithPayment() {
        let draft = EnglishFixture.single("lunch noodles 180 with cash")
        #expect(draft.items.map(\.name) == ["Noodles"])
        #expect(draft.items.map(\.amount) == [180])
        #expect(draft.items.first?.categoryName == "Food")
        #expect(draft.paymentName == "Cash")
        #expect(draft.isNewPayment == false)
    }

    @Test("商家、數量、多品項、card 對到信用卡")
    func merchantQuantityAndCard() {
        let draft = EnglishFixture.single("Two coffees 90 and a bagel 35 at 7-Eleven, paid by card")
        #expect(draft.merchant == "7-Eleven")
        #expect(draft.items.map(\.name) == ["Coffees", "Bagel"])
        #expect(draft.items.map(\.quantity) == [2, 1])
        #expect(draft.items.map(\.amount) == [90, 35])
        #expect(draft.items.allSatisfy { $0.categoryName == "Food" })
        #expect(draft.paymentName == "Credit card")
    }

    @Test("新付款方式用英文名稱，標示新增")
    func newPaymentMethod() {
        let draft = EnglishFixture.single("Bought a latte for 140 at Starbucks using Apple Pay")
        #expect(draft.merchant == "Starbucks")
        #expect(draft.items.map(\.name) == ["Latte"])
        #expect(draft.paymentName == "Apple Pay")
        #expect(draft.isNewPayment)
    }

    @Test("組合價：只有最後一項有金額時平均分配", arguments: [
        "Yesterday I had a burger and fries for $150",
        "yesterday a burger and fries 150 dollars"
    ])
    func comboPrice(text: String) {
        let draft = EnglishFixture.single(text)
        #expect(draft.day == Fixture.today.adding(days: -1, calendar: Fixture.calendar))
        #expect(draft.items.map(\.name) == ["Burger", "Fries"])
        #expect(draft.items.map(\.amount) == [75, 75])
        #expect(draft.items.allSatisfy { $0.isAllocated })
        #expect(draft.sharedTotal == 150)
    }

    @Test("句尾總額分配給缺金額的品項")
    func explicitTotal() {
        let draft = EnglishFixture.single("a sandwich and a coffee 120 total with cash")
        #expect(draft.items.map(\.amount) == [60, 60])
        #expect(draft.sharedTotal == 120)
        #expect(draft.paymentName == "Cash")
    }

    @Test("千分位與小數金額")
    func formattedAmount() {
        let draft = EnglishFixture.single("Groceries 1,250.50 at Costco on my credit card")
        #expect(draft.merchant == "Costco")
        #expect(draft.items.map(\.amount) == [1251])
        #expect(draft.paymentName == "Credit card")
    }

    @Test("兩個地點各自付款")
    func twoStores() {
        let drafts = EnglishFixture.parse(
            "Got coffee 45 at Starbucks with cash, then went to FamilyMart and bought milk 60 and bread 35 with credit card"
        )
        #expect(drafts.map(\.merchant) == ["Starbucks", "FamilyMart"])
        #expect(drafts.map(\.paymentName) == ["Cash", "Credit card"])
        #expect(drafts[1].items.map(\.name) == ["Milk", "Bread"])
    }

    @Test("只有最後一站講付款方式時套用全部")
    func sharedTrailingPayment() {
        let drafts = EnglishFixture.parse("Breakfast at McDonald's 120, then at Subway sandwich 150 with cash")
        #expect(drafts.map(\.merchant) == ["McDonald's", "Subway"])
        #expect(drafts.map(\.paymentName) == ["Cash", "Cash"])
    }

    @Test("收入")
    func income() {
        let draft = EnglishFixture.single("Salary 52000 into bank account")
        #expect(draft.kind == .income)
        #expect(draft.items.map(\.amount) == [52000])
        #expect(draft.items.first?.categoryName == "Salary")
        #expect(draft.paymentName == "Bank account")
    }

    @Test("轉帳")
    func transfer() {
        let draft = EnglishFixture.single("transfer 5000 from bank to cash")
        #expect(draft.kind == .transfer)
        #expect(draft.paymentName == "Bank account")
        #expect(draft.transferToName == "Cash")
        #expect(draft.items.first?.amount == 5000)
    }

    @Test("上週五＋同行者不當品項")
    func lastWeekdayAndCompanions() {
        let draft = EnglishFixture.single("last friday dinner with friends at Din Tai Fung 1200 paid with LINE Pay")
        // 2026/12/17 是週四，上週五是 12/11
        #expect(draft.day == DayKey(year: 2026, month: 12, day: 11))
        #expect(draft.merchant == "Din Tai Fung")
        #expect(draft.items.map(\.name) == ["Dinner"])
        #expect(draft.paymentName == "LINE Pay")
    }

    @Test("單價 each 乘上數量；只有數量時金額留空")
    func eachAndQuantityOnly() {
        #expect(EnglishFixture.single("2 donuts 25 each").items.first?.amount == 50)
        let quantityOnly = EnglishFixture.single("2 donuts").items.first
        #expect(quantityOnly?.quantity == 2)
        #expect(quantityOnly?.amount == nil)
    }

    @Test("金額後的目的地片語不進品名；撞名品牌要有 at 才算商家")
    func trailingPhraseAndAmbiguousBrand() {
        let uber = EnglishFixture.single("Uber 320 to the airport")
        #expect(uber.items.map(\.name) == ["Uber"])
        #expect(uber.items.first?.categoryName == "Transport")
        #expect(EnglishFixture.single("subway 30").merchant == nil)
    }

    @Test("整字比對：steak 不會因為含 tea 被誤判")
    func wholeWordMatch() {
        #expect(EnglishFixture.single("steak 680").items.first?.categoryName == "Food")
        #expect(CategoryClassifier.contains("steak", keyword: "tea") == false)
    }

    @Test("中文帳本也能用英文記帳，名稱對到中文帳戶與分類")
    func englishInputWithChineseLedger() {
        let drafts = RuleParser.parseSegments("coffee 45 with cash", context: Fixture.context, language: .english)
        #expect(drafts.first?.paymentName == "現金")
        #expect(drafts.first?.items.first?.categoryName == "飲食")
    }

    @Test("英文設定下打中文仍用中文解析")
    func chineseInputInEnglishMode() {
        let drafts = RuleParser.parseSegments("午餐牛肉麵180用現金", context: EnglishFixture.context, language: .english)
        #expect(drafts.first?.items.first?.name == "牛肉麵")
        #expect(drafts.first?.paymentName == "Cash")
        #expect(drafts.first?.items.first?.categoryName == "Food")
    }
}

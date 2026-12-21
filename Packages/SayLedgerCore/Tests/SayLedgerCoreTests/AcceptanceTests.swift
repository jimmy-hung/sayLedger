import Foundation
import Testing
@testable import SayLedgerCore

/// 規格驗收案例。每次修改解析邏輯都必須全部通過。
enum Fixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        return calendar
    }()

    static let today = DayKey(year: 2026, month: 12, day: 17)

    static let context = ParseContext(
        today: today,
        calendar: calendar,
        accountNames: ["現金", "銀行帳戶", "悠遊卡"],
        expenseCategories: ["飲食", "交通", "購物", "日用品", "居住", "娛樂", "醫療", "教育", "人際", "家庭", "訂閱", "其他"],
        incomeCategories: ["薪資", "獎金", "投資", "兼職", "退款", "其他收入"]
    )

    static func parse(_ text: String) -> ParseDraft {
        RuleParser.parse(text, context: context)
    }
}

@Suite("驗收案例")
struct AcceptanceTests {
    @Test("1. 同句多品項＋句尾付款方式")
    func merchantWithTailPayment() {
        let draft = Fixture.parse("在康是美買衛生紙69膠帶25用現金付款")
        #expect(draft.merchant == "康是美")
        #expect(draft.items.map(\.name) == ["衛生紙", "膠帶"])
        #expect(draft.items.map(\.amount) == [69, 25])
        #expect(draft.items.allSatisfy { $0.categoryName == "日用品" })
        #expect(draft.paymentName == "現金")
        #expect(draft.needsPaymentMethod == false)
    }

    @Test("2. 逗號／全形逗號／頓號／混用拆分結果相同", arguments: [
        "衛生紙69，膠帶25，電池40用現金付款",
        "衛生紙69,膠帶25,電池40用現金付款",
        "衛生紙69、膠帶25、電池40用現金付款",
        "衛生紙69、膠帶25，電池40用現金付款"
    ])
    func commaSplitting(text: String) {
        let draft = Fixture.parse(text)
        #expect(draft.items.map(\.name) == ["衛生紙", "膠帶", "電池"])
        #expect(draft.items.map(\.amount) == [69, 25, 40])
        #expect(draft.paymentName == "現金")
    }

    @Test("3. 缺金額品項保留，不合併不丟棄")
    func missingAmountIsKept() {
        let draft = Fixture.parse("衛生紙69，膠帶，電池40")
        #expect(draft.items.map(\.name) == ["衛生紙", "膠帶", "電池"])
        #expect(draft.items.map(\.amount) == [69, nil, 40])
        #expect(draft.hasMissingAmount)
    }

    @Test("3b. 有總額時缺額以餘額分配並標示")
    func missingAmountAllocatedFromTotal() {
        let draft = Fixture.parse("衛生紙69，膠帶，電池40，總共130現金")
        #expect(draft.items.map(\.amount) == [69, 21, 40])
        #expect(draft.items[1].isAllocated)
        #expect(draft.totalAmount == 130)
    }

    @Test("4. 組合總額平均分配")
    func comboTotalAllocation() {
        let draft = Fixture.parse("今天在餐車點了蘑菇鐵板麵和玉米蛋餅花了95現金付款")
        #expect(draft.merchant == "餐車")
        #expect(draft.items.map(\.name) == ["蘑菇鐵板麵", "玉米蛋餅"])
        #expect(draft.items.map(\.amount) == [48, 47])
        #expect(draft.items.allSatisfy { $0.isAllocated })
        #expect(draft.items.allSatisfy { $0.categoryName == "飲食" })
        #expect(draft.paymentName == "現金")
        #expect(draft.day == Fixture.today)
    }

    @Test("5. 早餐組合價拆兩項")
    func breakfastCombo() {
        let draft = Fixture.parse("熱壓吐司加大杯冰拿鐵95現金")
        #expect(draft.items.map(\.name) == ["熱壓吐司", "大杯冰拿鐵"])
        #expect(draft.items.map(\.amount) == [48, 47])
        #expect(draft.totalAmount == 95)
        #expect(draft.items.allSatisfy { $0.categoryName == "飲食" })
    }

    @Test("6. 兩杯分解茶 → 數量 2、金額 56、飲食")
    func quantity() {
        let draft = Fixture.parse("兩杯分解茶56現金")
        #expect(draft.items.count == 1)
        #expect(draft.items.first?.name == "分解茶")
        #expect(draft.items.first?.quantity == 2)
        #expect(draft.items.first?.amount == 56)
        #expect(draft.items.first?.categoryName == "飲食")
    }

    @Test("7a. 千分位不拆")
    func thousandsSeparator() {
        let draft = Fixture.parse("耳機1,299用現金付款")
        #expect(draft.items.map(\.amount) == [1299])
        #expect(draft.items.first?.name == "耳機")
    }

    @Test("7b. 日期後的逗號不拆")
    func commaAfterDate() {
        let draft = Fixture.parse("12月16日，午餐180現金")
        #expect(draft.day == DayKey(year: 2026, month: 12, day: 16))
        #expect(draft.items.map(\.amount) == [180])
        #expect(draft.paymentName == "現金")
    }

    @Test("7c. 備註片段不拆成品項")
    func commentaryGoesToMemo() {
        let draft = Fixture.parse("咖啡，很好喝，60元現金")
        #expect(draft.items.map(\.name) == ["咖啡"])
        #expect(draft.items.map(\.amount) == [60])
        #expect(draft.memo == "很好喝")
    }

    @Test("8. 沒講付款方式 → 要求補充，不可套預設")
    func missingPaymentIsNotDefaulted() {
        let draft = Fixture.parse("午餐牛肉麵180")
        #expect(draft.paymentName == nil)
        #expect(draft.needsPaymentMethod)
        #expect(draft.items.first?.name == "牛肉麵")
    }

    @Test("9. 具名的新付款方式 → 標記為新增")
    func newPaymentMethod() {
        let draft = Fixture.parse("午餐180用街口支付付款")
        #expect(draft.paymentName == "街口支付")
        #expect(draft.isNewPayment)
        #expect(draft.items.map(\.amount) == [180])
    }

    @Test("10. 同商家品名與價格分開說")
    func namesThenPrices() {
        let draft = Fixture.parse("我在 seven 買了熱壓吐司配咖啡，也買了一包薯片，吐司59咖啡35薯片60")
        #expect(draft.merchant == "7-ELEVEN")
        #expect(draft.items.map(\.name) == ["熱壓吐司", "咖啡", "薯片"])
        #expect(draft.items.map(\.amount) == [59, 35, 60])
    }

    @Test("11. 相對日期與中文數字")
    func relativeDateAndChineseNumber() {
        let draft = Fixture.parse("昨天晚餐一百八現金")
        #expect(draft.day == DayKey(year: 2026, month: 12, day: 16))
        #expect(draft.items.map(\.amount) == [180])
        #expect(draft.paymentName == "現金")
    }

    @Test("12. 轉帳")
    func transfer() {
        let draft = Fixture.parse("從銀行帳戶轉5000到現金")
        #expect(draft.kind == .transfer)
        #expect(draft.paymentName == "銀行帳戶")
        #expect(draft.transferToName == "現金")
        #expect(draft.totalAmount == 5000)
    }
}

@Suite("其他解析")
struct ParsingExtraTests {
    @Test("多筆餐費")
    func meals() {
        let draft = Fixture.parse("早餐60午餐150晚餐220用悠遊卡付")
        #expect(draft.items.map(\.amount) == [60, 150, 220])
        #expect(draft.paymentName == "悠遊卡")
    }

    @Test("店名含中文數字不轉成金額")
    func numeralInName() {
        #expect(Fixture.parse("五十嵐珍奶55現金").items.map(\.amount) == [55])
        #expect(Fixture.parse("一蘭拉麵三百二十元現金").items.map(\.amount) == [320])
    }

    @Test("收入")
    func income() {
        let draft = Fixture.parse("發薪水5萬入銀行帳戶")
        #expect(draft.kind == .income)
        #expect(draft.items.map(\.amount) == [50000])
        #expect(draft.items.first?.name == "薪水")
        #expect(draft.items.first?.categoryName == "薪資")
        #expect(draft.paymentName == "銀行帳戶")
    }

    @Test("上週五")
    func lastFriday() {
        #expect(Fixture.parse("上週五高鐵票1490刷卡").day == DayKey(year: 2026, month: 12, day: 11))
    }

    @Test("超商組合價＋飲料簡稱")
    func convenienceStoreCombo() {
        let draft = Fixture.parse("我在seven買了飯糰+大冰拿共95元現金支付")
        #expect(draft.merchant == "7-ELEVEN")
        #expect(draft.items.map(\.name) == ["飯糰", "大冰拿"])
        #expect(draft.items.map(\.amount) == [48, 47])
        #expect(draft.items.allSatisfy { $0.categoryName == "飲食" })
        #expect(draft.paymentName == "現金")
    }

    @Test("組合總額：句尾總額涵蓋全部")
    func sharedTotalCoversAll() {
        let draft = Fixture.parse("我在seven買了飯糰+大冰拿共95元現金支付")
        #expect(draft.sharedTotal == 95)
        #expect(draft.sharedTotalCoversAll)
    }

    @Test("組合總額：後面還有其他品項時只代表前一組")
    func sharedTotalForGroupOnly() {
        let draft = Fixture.parse("飯糰+大冰拿共95，茶葉蛋13現金")
        #expect(draft.items.map(\.name) == ["飯糰", "大冰拿", "茶葉蛋"])
        #expect(draft.items.map(\.amount) == [48, 47, 13])
        #expect(draft.sharedTotal == 95)
        #expect(draft.sharedTotalCoversAll == false)
    }

    @Test("組合總額只對應單一品項時，金額就是原值、不標示分配")
    func groupTotalForSingleItemIsNotAllocated() {
        let draft = Fixture.parse("飯糰共45，茶葉蛋13現金")
        #expect(draft.items.map(\.name) == ["飯糰", "茶葉蛋"])
        #expect(draft.items.map(\.amount) == [45, 13])
        #expect(draft.items.allSatisfy { !$0.isAllocated })
    }

    @Test("總額比已知合計少 → 提出警告")
    func totalTooSmall() {
        let draft = Fixture.parse("衛生紙69，膠帶，電池40，總共100現金")
        #expect(draft.warnings.contains(.totalTooSmall(total: 100, knownAmount: 109)))
        #expect(draft.items[1].amount == nil)
    }

    @Test("時段＋$金額＋街口Pay：不殘留在品名", arguments: [
        "早上在seven買了復航飯糰加大杯冰拿鐵花了$95用街口Pay",
        "早上在seven買了復航飯糰加大杯冰拿鐵花了NT$95用街口 Pay",
        "早上在seven買了復航飯糰加大杯冰拿鐵花了95用街口支付"
    ])
    func timeWordCurrencyAndJkoPay(text: String) {
        let draft = Fixture.parse(text)
        #expect(draft.merchant == "7-ELEVEN")
        #expect(draft.paymentName == "街口支付")
        #expect(draft.items.map(\.name) == ["復航飯糰", "大杯冰拿鐵"])
        #expect(draft.items.map(\.amount) == [48, 47])
        #expect(draft.sharedTotal == 95)
    }

    @Test("下午茶不被當成時段剝掉")
    func afternoonTeaKept() {
        #expect(Fixture.parse("下午茶120現金").items.map(\.name) == ["下午茶"])
    }

    @Test("口語付款方式", arguments: [
        ("中午便當100付現", "現金"),
        ("晚上吃牛肉麵180現金付", "現金"),
        ("計程車250用台灣Pay", "台灣Pay"),
        ("計程車250用台灣 Pay", "台灣Pay"),
        ("在家樂福買菜花了560用全支付", "全支付"),
        ("加油1200元用中油Pay", "中油Pay"),
        ("捷運30嗶悠遊卡", "悠遊卡"),
        ("公車15嗶一卡通", "一卡通"),
        ("在7-11買了御飯糰加茶葉蛋共48元用iPASS", "一卡通"),
        ("在康是美買了洗髮精199和牙膏89用全盈支付", "全盈+PAY"),
        ("在全家買了咖啡45用icash", "icash Pay"),
        ("喝珍奶60悠遊付", "悠遊付"),
        ("午餐150用Google Pay", "Google Pay")
    ])
    func spokenPayments(text: String, payment: String) {
        let draft = Fixture.parse(text)
        #expect(draft.paymentName == payment)
        // 付款方式不可殘留成品項
        #expect(draft.items.allSatisfy { $0.amount != nil })
    }

    @Test("口語品項：贅字、承接詞、同行者、總額說法", arguments: [
        ("晚上吃牛肉麵180現金付", ["牛肉麵"], [180]),
        ("在全聯買衛生紙199，總共是199元用信用卡", ["衛生紙"], [199]),
        ("在康是美買了洗髮精199和牙膏89用全盈支付", ["洗髮精", "牙膏"], [199, 89]),
        ("在全家買了咖啡45然後買了麵包35", ["咖啡", "麵包"], [45, 35]),
        ("下午茶在路易莎買了蛋糕加拿鐵花了150", ["蛋糕", "拿鐵"], [75, 75]),
        ("在家樂福買東西花了TWD 300", ["東西"], [300]),
        ("午餐跟同事吃拉麵220用街口", ["拉麵"], [220]),
        ("晚餐跟朋友一起吃火鍋800刷卡", ["火鍋"], [800]),
        ("珍奶跟雞排共120", ["珍奶", "雞排"], [60, 60])
    ] as [(String, [String], [Int])])
    func spokenItems(text: String, names: [String], amounts: [Int]) {
        let draft = Fixture.parse(text)
        #expect(draft.items.map(\.name) == names)
        #expect(draft.items.map(\.amount) == amounts.map(Optional.some))
    }

    @Test("以贅字開頭的品名不可剝", arguments: [
        ("和牛便當350現金", "和牛便當"),
        ("吃到飽599刷卡", "吃到飽")
    ])
    func fillerLikeNamesKept(text: String, name: String) {
        #expect(Fixture.parse(text).items.map(\.name) == [name])
    }

    @Test("小7 → 7-ELEVEN")
    func smallSevenAlias() {
        #expect(Fixture.parse("在小7買了飯糰35元").merchant == "7-ELEVEN")
    }

    @Test("單一品項不需要選擇組合")
    func singleItemHasNoSharedTotal() {
        let draft = Fixture.parse("午餐花了180現金")
        #expect(draft.sharedTotal == nil)
        #expect(draft.sharedTotalCoversAll == false)
        #expect(draft.items.map(\.amount) == [180])
        #expect(draft.items.first?.isAllocated == false)
    }

    @Test("疑似錯字：只偵測不自動改")
    func typoSuspects() {
        let text = "我在seven賣了飯糰+大冰拿共95元現金支付"
        let suspects = TypoDetector.suspects(in: text)
        #expect(suspects == [TypoSuspect(original: "賣了", suggestion: "買了")])
        let fixed = TypoDetector.apply(suspects, to: text)
        #expect(Fixture.parse(fixed).items.map(\.name) == ["飯糰", "大冰拿"])
    }

    @Test("學習偏好優先")
    func learnedCategory() {
        var context = Fixture.context
        context.learnedCategories = ["分解茶": "其他"]
        let draft = RuleParser.parse("分解茶56現金", context: context)
        #expect(draft.items.first?.categoryName == "其他")
    }
}

@Suite("中文數字")
struct ChineseNumberTests {
    @Test(arguments: [
        ("一百八", 180), ("三千五", 3500), ("兩萬五", 25000), ("一百零五", 105),
        ("十二", 12), ("二十", 20), ("五", 5), ("一千二百三十四", 1234)
    ])
    func parse(text: String, expected: Int) {
        #expect(ChineseNumber.parse(text) == expected)
    }
}

@Suite("帳務月份")
struct PeriodTests {
    @Test("起始日 1 號")
    func startOfMonth() {
        let range = PeriodCalculator.range(for: LedgerMonth(year: 2026, month: 2), startDay: 1, calendar: Fixture.calendar)
        #expect(range.lowerBound == DayKey(year: 2026, month: 2, day: 1))
        #expect(range.upperBound == DayKey(year: 2026, month: 2, day: 28))
    }

    @Test("起始日 25 號跨年")
    func payday() {
        let day = DayKey(year: 2027, month: 1, day: 10)
        let month = PeriodCalculator.month(containing: day, startDay: 25)
        #expect(month == LedgerMonth(year: 2026, month: 12))
        let range = PeriodCalculator.range(for: month, startDay: 25, calendar: Fixture.calendar)
        #expect(range.lowerBound == DayKey(year: 2026, month: 12, day: 25))
        #expect(range.upperBound == DayKey(year: 2027, month: 1, day: 24))
    }

    @Test("分配金額")
    func allocation() {
        #expect(Allocation.split(total: 95, count: 2) == [48, 47])
        #expect(Allocation.split(total: 10, count: 3) == [4, 3, 3])
    }
}

@Suite("多地點分段")
struct StoreSegmentTests {
    private func segments(_ text: String) -> [ParseDraft] {
        RuleParser.parseSegments(text, context: Fixture.context)
    }

    @Test("然後去：各段各自商家，沒講付款方式維持 nil")
    func thenGoTo() {
        let drafts = segments("早上在seven買了一個地瓜$40然後去餐車買了一個小碗麵線$55")
        #expect(drafts.map(\.merchant) == ["7-ELEVEN", "餐車"])
        #expect(drafts.map { $0.items.map(\.name) } == [["地瓜"], ["小碗麵線"]])
        #expect(drafts.map { $0.items.map(\.amount) } == [[40], [55]])
        #expect(drafts.allSatisfy { $0.paymentName == nil })
        #expect(drafts.allSatisfy { $0.items.allSatisfy { $0.categoryName == "飲食" } })
    }

    @Test("只有最後一段講付款方式 → 套用全部")
    func tailPaymentAppliesToAll() {
        let drafts = segments("在全家買咖啡45，再去全聯買衛生紙199用現金")
        #expect(drafts.map(\.merchant) == ["全家便利商店", "全聯"])
        #expect(drafts.map(\.paymentName) == ["現金", "現金"])
    }

    @Test("各段付款方式不同 → 各自套用")
    func perSegmentPayment() {
        let drafts = segments("在全家買了咖啡45、麵包35、茶葉蛋13用悠遊卡，再去全聯買了衛生紙199、洗衣精259、牙膏89、醬油75、米350用信用卡，然後去藥局買口罩120用現金")
        #expect(drafts.map(\.merchant) == ["全家便利商店", "全聯", "藥局"])
        #expect(drafts.map(\.paymentName) == ["悠遊卡", "信用卡", "現金"])
        #expect(drafts.map(\.items.count) == [3, 5, 1])
        #expect(drafts.map(\.totalAmount) == [93, 972, 120])
    }

    @Test("前段講、後段沒講 → 後段維持 nil，不往後套")
    func earlyPaymentNotPropagated() {
        let drafts = segments("昨天在全家買咖啡45用悠遊卡，然後去全聯買衛生紙199")
        #expect(drafts.map(\.paymentName) == ["悠遊卡", nil])
        #expect(drafts.allSatisfy { $0.day == DayKey(year: 2026, month: 12, day: 16) })
    }

    @Test("逗號直接接「在X買」也算換地點")
    func commaThenAt() {
        let drafts = segments("在全家買咖啡45，在全聯買衛生紙199")
        #expect(drafts.map(\.merchant) == ["全家便利商店", "全聯"])
    }

    @Test("沒有新地點不切段，結果與 parse 相同", arguments: [
        "咖啡45然後去買麵包35",
        "在康是美買衛生紙69膠帶25用現金付款",
        "衛生紙69，膠帶，電池40，總共130現金",
        "在seven買飯糰+大冰拿共95，茶葉蛋13",
        "吃到飽599刷卡",
        "從銀行轉5000到現金"
    ])
    func singleSegmentUnchanged(text: String) {
        let drafts = segments(text)
        #expect(drafts.count == 1)
        if text != "咖啡45然後去買麵包35" {
            #expect(drafts.first == Fixture.parse(text))
        }
    }

    @Test("沒有新地點時，「然後去買」不殘留在品名")
    func goWithoutStore() {
        #expect(segments("咖啡45然後去買麵包35").first?.items.map(\.name) == ["咖啡", "麵包"])
    }

    @Test("全家／全聯同長度：取句中先出現的商家（結果固定）")
    func earliestMerchantWins() {
        #expect(Fixture.parse("全聯買衛生紙199，順手拿了全家的袋子").merchant == "全聯")
        #expect(Fixture.parse("全家咖啡45").merchant == "全家便利商店")
    }
}

import Foundation

/// 강아지에게 위험할 수 있는 음식 안내. 어떤 음식도 "안전하다"고 단정하지 않는다.
/// 확인한 날: 2026-12-29
public struct Food: Identifiable, Hashable, Sendable {
    public enum Level: Int, Comparable, CaseIterable, Sendable {
        case danger, caution, prepare
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

        public var title: String {
            switch self {
            case .danger: "위험해요"
            case .caution: "주의해요"
            case .prepare: "손질이 필요해요"
            }
        }
    }

    public enum Source: String, Sendable {
        case merck = "https://www.merckvetmanual.com/special-pet-topics/poisoning/food-hazards"
        case aspca = "https://www.aspca.org/pet-care/aspca-poison-control/people-foods-avoid-feeding-your-pets"
        case akc = "https://www.akc.org/expert-advice/nutrition/fruits-vegetables-dogs-can-and-cant-eat/"

        public var title: String {
            switch self {
            case .merck: "머크 수의학 매뉴얼"
            case .aspca: "미국동물학대방지협회(ASPCA)"
            case .akc: "미국켄넬클럽(AKC)"
            }
        }
    }

    public var id: String
    public var name: String
    public var level: Level
    public var text: String
    public var source: Source
    /// 찾기에 쓰는 다른 이름.
    public var aliases: [String]
    /// 성분표에서 찾을 낱말. 비어 있으면 성분표에서 찾지 않는다.
    public var ingredients: [String]
    /// 아이폰의 사진 분류가 돌려주는 이름.
    public var visionLabels: [String]

    public static let all: [Food] = [
        .init("chocolate", "초콜릿·코코아", .danger, "구토, 떨림, 발작을 일으키고 심하면 목숨이 위험해요. 진할수록 더 위험해요. 증상은 보통 먹은 뒤 6~12시간에 시작돼요.", .merck, ["초코", "카카오", "코코아", "브라우니"], ["초콜릿", "초콜렛", "코코아", "카카오"], ["chocolate", "chocolate_chip", "brownie", "fondue"]),
        .init("grape", "포도·건포도", .danger, "적은 양으로도 콩팥이 망가질 수 있어요. 처음에는 멀쩡해 보여도 1~3일 안에 콩팥이 나빠질 수 있어요.", .merck, ["샤인머스캣", "청포도", "거봉", "머루"], ["포도", "건포도"], ["grape", "raisin"]),
        .init("xylitol", "자일리톨", .danger, "빠르면 30분 안에 혈당이 떨어져 기운이 빠지고 발작할 수 있어요. 간이 상할 수도 있어요. 껌, 사탕, 치약에 들어 있어요.", .merck, ["껌", "무설탕", "치약"], ["자일리톨", "자이리톨", "xylitol"], ["gum", "chewing_gum"]),
        .init("onion", "양파·파·마늘·부추", .danger, "적혈구를 망가뜨려 빈혈을 일으킬 수 있어요. 익히거나 가루로 만든 것도 피해 주세요.", .aspca, ["대파", "쪽파", "양파링", "마늘빵", "달래"], ["양파", "마늘", "대파", "쪽파", "파분말", "부추", "onion", "garlic"], ["onion", "garlic", "scallion", "leek", "chives"]),
        .init("macadamia", "마카다미아", .danger, "12시간 안에 구토, 힘 빠짐, 떨림, 열이 날 수 있어요.", .merck, ["견과류"], ["마카다미아"], ["macadamia"]),
        .init("alcohol", "술", .danger, "구토, 비틀거림, 호흡 곤란이 오고 목숨이 위험할 수 있어요.", .aspca, ["맥주", "소주", "와인", "막걸리"], ["주정", "에탄올"], ["beer", "wine", "red_wine", "white_wine", "liquor", "cocktail"]),
        .init("caffeine", "커피·카페인", .danger, "가슴이 빨리 뛰고 떨림이나 발작이 올 수 있어요. 커피 찌꺼기와 에너지 음료도 치워 주세요.", .aspca, ["원두", "에너지드링크", "녹차", "홍차", "차"], ["카페인", "커피"], ["coffee", "coffee_bean", "espresso"]),
        .init("dough", "생반죽", .danger, "배 속에서 부풀고 알코올이 생겨 응급 상황이 될 수 있어요.", .merck, ["빵 반죽", "효모", "이스트"], [], ["dough"]),
        .init("mushroom", "길에서 본 버섯", .danger, "야생 버섯 중에는 독이 있는 것이 있고, 사진으로는 구별할 수 없어요. 먹지 못하게 떼어 놓아 주세요.", .akc, ["야생버섯", "독버섯"], [], ["mushroom"]),
        .init("bone", "뼈", .danger, "뼛조각이 위와 장을 다치게 하거나 막아 수술이 필요할 수 있어요.", .aspca, ["치킨", "닭뼈", "족발", "갈비"], [], ["bone"]),
        .init("avocado", "아보카도", .caution, "씨, 껍질, 잎에 해로운 성분이 있고 과육은 기름져요. 씨를 삼키면 막힐 수도 있어요.", .akc, [], ["아보카도"], ["avocado", "guacamole"]),
        .init("cherry", "체리", .caution, "씨와 줄기, 잎에 해로운 성분이 있어요.", .akc, ["버찌", "앵두"], [], ["cherry"]),
        .init("tomato", "토마토", .caution, "초록색 부분과 줄기, 잎은 피해야 해요. 굳이 주지 않는 편이 좋아요.", .akc, ["방울토마토"], [], ["tomato"]),
        .init("nut", "아몬드·호두·피칸", .caution, "기름이 많아 구토와 설사, 췌장염을 일으킬 수 있어요.", .aspca, ["견과류", "땅콩"], ["아몬드", "호두", "피칸"], ["nut", "almond", "walnut", "pecan"]),
        .init("dairy", "우유·치즈·아이스크림", .caution, "유당을 잘 소화하지 못해 설사할 수 있어요.", .aspca, ["유제품", "요구르트", "요거트"], [], ["milk", "cheese", "ice_cream", "yogurt"]),
        .init("raw", "날고기·날달걀", .caution, "강아지와 사람 모두에게 해로운 균이 있을 수 있어요.", .aspca, ["육회", "생고기", "계란"], [], ["raw_meat", "steak", "egg"]),
        .init("salty", "짠 음식", .caution, "물을 많이 마시고 구토나 떨림이 올 수 있어요. 라면, 과자, 젓갈을 치워 주세요.", .aspca, ["라면", "과자", "감자칩", "김치", "햄"], [], ["pretzel", "potato_chip", "popcorn", "ramen", "bacon", "sausage"]),
        .init("citrus", "귤·오렌지·레몬", .caution, "껍질과 씨, 줄기는 피해야 해요. 과육도 배탈이 날 수 있어요.", .aspca, ["감귤", "한라봉", "자몽", "라임"], [], ["citrus_fruit", "orange", "lemon", "lime", "grapefruit"]),
        .init("apple", "사과", .prepare, "씨와 심을 빼고 과육만 조금 주세요.", .akc, [], [], ["apple"]),
        .init("pear", "배", .prepare, "씨와 심을 빼고 한입 크기로 조금만 주세요.", .akc, [], [], ["pear"]),
        .init("peach", "복숭아", .prepare, "씨에 해로운 성분이 있어요. 과육만 발라 조금 주세요.", .akc, ["천도복숭아"], [], ["peach", "nectarine"]),
        .init("mango", "망고", .prepare, "단단한 씨를 빼고 조금만 주세요. 당이 많아요.", .akc, [], [], ["mango"]),
        .init("watermelon", "수박", .prepare, "껍질과 씨는 장을 막을 수 있어요. 과육만 조금 주세요.", .akc, ["참외", "멜론"], [], ["watermelon", "melon", "cantaloupe"]),
        .init("banana", "바나나", .prepare, "당이 많아 간식으로 조금만 주세요. 껍질은 치워 주세요.", .akc, [], [], ["banana"]),
        .init("berry", "딸기·블루베리", .prepare, "깨끗이 씻어 조금만 주세요. 설탕에 절인 것은 피해 주세요.", .akc, ["베리"], [], ["strawberry", "blueberry"]),
        .init("carrot", "당근·오이", .prepare, "양념하지 않은 것을 한입 크기로 주세요. 큰 조각은 목에 걸릴 수 있어요.", .akc, [], [], ["carrot", "cucumber"]),
        .init("pumpkin", "호박", .prepare, "양념 없이 익혀 껍질을 벗기고 조금만 주세요.", .akc, ["단호박"], [], ["pumpkin", "squash"]),
        .init("broccoli", "브로콜리", .prepare, "익혀서 아주 조금만 주세요. 질긴 줄기는 목에 걸릴 수 있어요.", .akc, [], [], ["broccoli"]),
    ]

    init(_ id: String, _ name: String, _ level: Level, _ text: String, _ source: Source, _ aliases: [String], _ ingredients: [String], _ visionLabels: [String]) {
        self.id = id
        self.name = name
        self.level = level
        self.text = text
        self.source = source
        self.aliases = aliases
        self.ingredients = ingredients
        self.visionLabels = visionLabels
    }

    public static func search(_ query: String) -> [Food] {
        let q = query.filter { !$0.isWhitespace }.lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { f in ([f.name] + f.aliases).contains { $0.filter { !$0.isWhitespace }.lowercased().contains(q) } }
    }

    private static let byLabel = Dictionary(all.flatMap { f in f.visionLabels.map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
    public static func matching(visionLabel: String) -> Food? { byLabel[visionLabel.lowercased()] }
}

/// 포장지에서 읽은 글자에서 위험한 성분을 찾는다. 찾지 못했다고 안전한 것은 아니다. 글자를 잘못 읽었을 수 있다.
public enum IngredientScan {
    /// 이름만 비슷하고 다른 것. 포도당은 포도가 아니다.
    static let lookalikes = ["포도당", "포도씨유", "코코아버터향"]

    public static func dangers(in text: String) -> [Food] {
        var t = text.lowercased().filter { !$0.isWhitespace }
        for x in lookalikes { t = t.replacingOccurrences(of: x, with: "·") }
        return Food.all.filter { $0.ingredients.contains { t.contains($0) } }.sorted { $0.level < $1.level }
    }
}

/// 실시간 카메라의 한 장면만 보고 판단하면 화면이 깜빡이고 자주 틀린다. 여러 장면에서 거듭 보인 것만 알린다.
public struct FoodSpotter: Sendable {
    public static let window = 6, needed = 3
    public static let minConfidence = 0.25
    private var recent: [Set<String>] = []

    public init() {}

    /// 한 장면의 분류 결과를 넣고, 지금 화면에 알릴 음식을 받는다. 위험한 것이 먼저다.
    public mutating func see(_ labels: [(label: String, confidence: Double)]) -> [Food] {
        recent.append(Set(labels.filter { $0.confidence >= Self.minConfidence }.compactMap { Food.matching(visionLabel: $0.label)?.id }))
        if recent.count > Self.window { recent.removeFirst() }
        var counts: [String: Int] = [:]
        for ids in recent { for id in ids { counts[id, default: 0] += 1 } }
        return Food.all.filter { counts[$0.id, default: 0] >= Self.needed }
            .sorted { ($0.level, -counts[$0.id]!) < ($1.level, -counts[$1.id]!) }
    }
}

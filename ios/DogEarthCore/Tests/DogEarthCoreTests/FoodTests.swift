import Testing
@testable import DogEarthCore

@Suite struct FoodTests {
    @Test func namesAndLabelsAreUnambiguous() {
        #expect(Set(Food.all.map(\.id)).count == Food.all.count)
        let labels = Food.all.flatMap(\.visionLabels)
        #expect(Set(labels).count == labels.count)
    }

    @Test func searchFindsKoreanNames() {
        #expect(Food.search("샤인 머스캣").map(\.id) == ["grape"])
        #expect(Food.search("닭뼈").first?.level == .danger)
        #expect(Food.search("없는것").isEmpty)
    }

    @Test func readsLabelsWithoutFalseAlarm() {
        #expect(IngredientScan.dangers(in: "밀가루, 포도당, 정제소금").isEmpty)
        #expect(IngredientScan.dangers(in: "설탕, 양 파\n분말, 코코아매스").map(\.id) == ["chocolate", "onion"])
        #expect(IngredientScan.dangers(in: "포도당, 건포도 3%").map(\.id) == ["grape"])
        #expect(IngredientScan.dangers(in: "감미료(자일리톨)").map(\.id) == ["xylitol"])
    }

    @Test func spotterNeedsRepeatedSightings() {
        var s = FoodSpotter()
        #expect(s.see([("grape", 0.9)]).isEmpty)
        #expect(s.see([("grape", 0.1)]).isEmpty)
        #expect(s.see([("grape", 0.5), ("apple", 0.9)]).isEmpty)
        #expect(s.see([("grape", 0.5), ("apple", 0.9)]).map(\.id) == ["grape"])
        #expect(s.see([("apple", 0.9)]).map(\.id) == ["grape", "apple"])
        for _ in 0..<6 { _ = s.see([]) }
        #expect(s.see([]).isEmpty)
    }
}

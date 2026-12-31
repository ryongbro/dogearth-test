import DogEarthCore
import Foundation
import UserNotifications

/// 산책 알림을 아이폰에 맡긴다. 서버로 보내는 것은 없다.
final class ReminderCenter: NSObject, UNUserNotificationCenterDelegate {
    enum Answer: String { case start, walked, rest }
    private static let category = "walk"
    private let center = UNUserNotificationCenter.current()
    /// 알림의 단추를 눌렀을 때.
    var onAnswer: ((Answer) -> Void)?

    override init() {
        super.init()
        center.delegate = self
        let actions = [
            UNNotificationAction(identifier: Answer.start.rawValue, title: "산책 시작", options: .foreground),
            UNNotificationAction(identifier: Answer.walked.rawValue, title: "이미 다녀왔어요"),
            UNNotificationAction(identifier: Answer.rest.rawValue, title: "오늘은 쉴게요"),
        ]
        // 잠금화면에서 미리보기를 꺼 두면 내용 대신 이 문장만 보인다.
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: actions, intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: "할 말이 있어요")])
    }

    func requestPermission() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

    func schedule(_ reminders: [Reminder]) {
        // 끝내기를 잊은 산책의 알림은 남기고, 앞으로 한 달 치 산책 권유만 새로 짠다.
        let days = (0...31).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: .now).map(Self.id) }
        center.removePendingNotificationRequests(withIdentifiers: days)
        // 이미 온 오늘 알림도 앱을 열었거나 산책을 마쳤으면 할 일이 끝났다.
        center.removeDeliveredNotifications(withIdentifiers: days)
        for r in reminders {
            let c = UNMutableNotificationContent()
            c.title = r.title
            c.body = r.body
            c.categoryIdentifier = Self.category
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.fireAt)
            center.add(UNNotificationRequest(identifier: Self.id(r.fireAt), content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    private static func id(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return "walk-\(c.year!)-\(c.month!)-\(c.day!)"
    }

    /// 산책을 켜 둔 채 30분 동안 움직이지 않으면 한 번 알린다. 움직일 때마다 뒤로 미룬다. 알림을 허락하지 않았으면 조용히 지나간다.
    func remindToEnd(dogName: String) {
        let c = UNMutableNotificationContent()
        c.title = dogName
        c.body = "우리 산책 다 했나요? 30분째 같은 자리예요. 끝낼 때 마지막으로 걸은 때까지만 저장할 수 있어요."
        center.add(UNNotificationRequest(identifier: "still", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)))
    }

    func cancelRemindToEnd() {
        center.removePendingNotificationRequests(withIdentifiers: ["still"])
        center.removeDeliveredNotifications(withIdentifiers: ["still"])
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let answer = Answer(rawValue: response.actionIdentifier) else { return }
        await MainActor.run { onAnswer?(answer) }
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [] }
}

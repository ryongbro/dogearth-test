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
        center.removeAllPendingNotificationRequests()
        for r in reminders {
            let c = UNMutableNotificationContent()
            c.title = r.title
            c.body = r.body
            c.categoryIdentifier = Self.category
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.fireAt)
            center.add(UNNotificationRequest(identifier: "walk-\(when.year!)-\(when.month!)-\(when.day!)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let answer = Answer(rawValue: response.actionIdentifier) else { return }
        await MainActor.run { onAnswer?(answer) }
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [] }
}

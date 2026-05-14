import UIKit

final class CountdownButton: UIButton {
    private var timer: Timer?
    private var remaining: Int = 0
    private var defaultTitle: String = "Send Code"

    func setDefaultTitle(_ title: String) {
        defaultTitle = title
        if timer == nil {
            setTitle(title, for: .normal)
        }
    }

    func startCountdown(seconds: Int = 60) {
        invalidateTimer()
        remaining = seconds
        isEnabled = false
        setTitle("Resend in \(remaining)s", for: .disabled)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.remaining -= 1
            if self.remaining <= 0 {
                self.invalidateTimer()
                self.isEnabled = true
                self.setTitle(self.defaultTitle, for: .normal)
            } else {
                self.setTitle("Resend in \(self.remaining)s", for: .disabled)
            }
        }
    }

    deinit { invalidateTimer() }

    private func invalidateTimer() {
        timer?.invalidate()
        timer = nil
    }
}

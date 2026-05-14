import UIKit

class AuthBaseViewController: UIViewController {
    let repository: AuthRepositoryType
    let metrics: AuthMetricsRecorderType
    private var loadingOverlay: AuthLoadingOverlay?

    init(
        repository: AuthRepositoryType,
        metrics: AuthMetricsRecorderType = AuthMetricsRecorder.shared
    ) {
        self.repository = repository
        self.metrics = metrics
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    func showLoading() {
        guard loadingOverlay == nil else { return }
        loadingOverlay = AuthLoadingOverlay.show(in: view)
        view.isUserInteractionEnabled = false
    }

    func hideLoading() {
        loadingOverlay?.dismiss()
        loadingOverlay = nil
        view.isUserInteractionEnabled = true
    }

    func showError(_ error: AuthError) {
        let alert = UIAlertController(
            title: "Sign-in failed",
            message: error.errorDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    func dismissLoginFlow() {
        let presenting = navigationController?.presentingViewController ?? presentingViewController
        presenting?.dismiss(animated: true)
    }
}

import UIKit

final class FeedEditControlPanelView: UIView {
    private let clothingRedButton = UIButton(type: .system)
    private let clothingBlueButton = UIButton(type: .system)
    private let faceAButton = UIButton(type: .system)
    private let faceBButton = UIButton(type: .system)
    private let confirmButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    var onAction: ((FeedCardEditAction) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupLayout()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(state: FeedCardEditOverlayState) {
        let isEnabled = state.isSessionReady && !state.isRendering
        [clothingRedButton, clothingBlueButton, faceAButton, faceBButton].forEach { button in
            button.isEnabled = isEnabled
            button.alpha = isEnabled ? 1 : 0.6
        }
        confirmButton.isEnabled = state.isSessionReady && !state.isRendering
        confirmButton.alpha = confirmButton.isEnabled ? 1 : 0.7
        confirmButton.setTitle(state.isRendering ? "Rendering..." : "Render HQ", for: .normal)

        clothingRedButton.backgroundColor = state.selectedColor == "Red" ? .systemRed.withAlphaComponent(0.2) : .tertiarySystemBackground
        clothingBlueButton.backgroundColor = state.selectedColor == "Blue" ? .systemBlue.withAlphaComponent(0.2) : .tertiarySystemBackground
        faceAButton.backgroundColor = state.selectedFace == "Face-A" ? .systemTeal.withAlphaComponent(0.2) : .tertiarySystemBackground
        faceBButton.backgroundColor = state.selectedFace == "Face-B" ? .systemTeal.withAlphaComponent(0.2) : .tertiarySystemBackground
    }

    private func setupViews() {
        backgroundColor = .clear

        configureButton(clothingRedButton, title: "Cloth Red")
        configureButton(clothingBlueButton, title: "Cloth Blue")
        configureButton(faceAButton, title: "Face-A")
        configureButton(faceBButton, title: "Face-B")

        confirmButton.setTitle("Render HQ", for: .normal)
        confirmButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        confirmButton.backgroundColor = .systemGreen.withAlphaComponent(0.18)
        confirmButton.layer.cornerRadius = 8

        closeButton.setTitle("Close", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        closeButton.backgroundColor = .tertiarySystemBackground
        closeButton.layer.cornerRadius = 8

        clothingRedButton.addTarget(self, action: #selector(didTapClothingRed), for: .touchUpInside)
        clothingBlueButton.addTarget(self, action: #selector(didTapClothingBlue), for: .touchUpInside)
        faceAButton.addTarget(self, action: #selector(didTapFaceA), for: .touchUpInside)
        faceBButton.addTarget(self, action: #selector(didTapFaceB), for: .touchUpInside)
        confirmButton.addTarget(self, action: #selector(didTapConfirm), for: .touchUpInside)
        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
    }

    private func setupLayout() {
        let firstRow = UIStackView(arrangedSubviews: [clothingRedButton, clothingBlueButton])
        firstRow.axis = .horizontal
        firstRow.spacing = 8
        firstRow.distribution = .fillEqually

        let secondRow = UIStackView(arrangedSubviews: [faceAButton, faceBButton])
        secondRow.axis = .horizontal
        secondRow.spacing = 8
        secondRow.distribution = .fillEqually

        let thirdRow = UIStackView(arrangedSubviews: [confirmButton, closeButton])
        thirdRow.axis = .horizontal
        thirdRow.spacing = 8
        thirdRow.distribution = .fillEqually

        let stack = UIStackView(arrangedSubviews: [firstRow, secondRow, thirdRow])
        stack.axis = .vertical
        stack.spacing = 8

        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func configureButton(_ button: UIButton, title: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        button.backgroundColor = .tertiarySystemBackground
        button.layer.cornerRadius = 8
    }

    @objc private func didTapClothingRed() {
        onAction?(.applyClothingColor("Red"))
    }

    @objc private func didTapClothingBlue() {
        onAction?(.applyClothingColor("Blue"))
    }

    @objc private func didTapFaceA() {
        onAction?(.applyFaceSwap("Face-A"))
    }

    @objc private func didTapFaceB() {
        onAction?(.applyFaceSwap("Face-B"))
    }

    @objc private func didTapConfirm() {
        onAction?(.confirmRender)
    }

    @objc private func didTapClose() {
        onAction?(.closePanel)
    }
}

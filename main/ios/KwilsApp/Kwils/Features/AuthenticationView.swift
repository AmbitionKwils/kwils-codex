import SwiftUI

struct AuthenticationView: View {
    enum Mode {
        case login
        case register
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let message: String

    @State private var mode: Mode = .login
    @State private var nickname = ""
    @State private var accountNumber = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    authHeader
                    welcomeHero
                    formCard
                    alternateLogin
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.white.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var authHeader: some View {
        HStack {
            ReferenceWordmark()
            Spacer()
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(width: 38, height: 38)
                    .background(ReferenceDesign.canvas, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    private var welcomeHero: some View {
        ZStack(alignment: .bottomLeading) {
            Image("home_camera_product")
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: 210)
                .clipped()
            LinearGradient(
                colors: [.black.opacity(0.9), .black.opacity(0.38), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            VStack(alignment: .leading, spacing: 8) {
                Text("欢迎回来")
                    .font(.system(size: 28, weight: .black))
                    .foregroundStyle(.white)
                Text("记录每一场精彩")
                    .font(.system(size: 24, weight: .black))
                    .foregroundStyle(ReferenceDesign.lime)
                Text("连接专业设备，管理比赛与高光")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var alternateLogin: some View {
        VStack(spacing: 12) {
            Text("登录即代表同意《用户协议》与《隐私政策》")
                .font(.caption2)
                .foregroundStyle(ReferenceDesign.tertiary)
        }
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                modeButton(.login, title: "登录")
                modeButton(.register, title: "注册")
            }
            .padding(4)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(ReferenceDesign.secondary)
            }
            if mode == .register { authField("球场昵称", text: $nickname) }
            authField("8 位数字账号", text: accountNumberBinding, isNumber: true)
                .accessibilityIdentifier("kwils.auth.account-number")
            authSecure("密码至少 8 位", text: $password)
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Brand.danger)
            }
            Button { Task { await submit() } } label: {
                HStack {
                    Spacer()
                    if isSubmitting { ProgressView().tint(ReferenceDesign.ink) }
                    else { Text(mode == .login ? "登录" : "注册并登录").fontWeight(.heavy) }
                    Spacer()
                }
                .padding(.vertical, 13)
            }
            .background(isValid ? ReferenceDesign.lime : ReferenceDesign.line, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(isValid ? ReferenceDesign.ink : ReferenceDesign.tertiary)
            .disabled(isSubmitting || !isValid)
            .padding(.top, 2)
        }
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ReferenceDesign.line) }
        .shadow(color: .black.opacity(0.055), radius: 16, y: 7)
    }

    private func modeButton(_ target: Mode, title: String) -> some View {
        Button {
            mode = target
            errorMessage = nil
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(mode == target ? ReferenceDesign.ink : ReferenceDesign.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(mode == target ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: mode == target ? .black.opacity(0.06) : .clear, radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private func authField(_ placeholder: String, text: Binding<String>, isNumber: Bool = false) -> some View {
        TextField(placeholder, text: text)
            .textInputAutocapitalization(isNumber ? .never : .sentences)
            .keyboardType(isNumber ? .numberPad : .default)
            .textContentType(isNumber ? .username : .nickname)
            .padding(14)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ReferenceDesign.line) }
    }

    private func authSecure(_ placeholder: String, text: Binding<String>) -> some View {
        SecureField(placeholder, text: text)
            .textContentType(mode == .login ? .password : .newPassword)
            .padding(14)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ReferenceDesign.line) }
    }

    private var isValid: Bool {
        accountNumber.count == 8 &&
        password.count >= 8 &&
        (mode == .login || !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var accountNumberBinding: Binding<String> {
        Binding(
            get: { accountNumber },
            set: { value in
                accountNumber = String(value.filter { $0 >= "0" && $0 <= "9" }.prefix(8))
            }
        )
    }

    @MainActor
    private func submit() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            switch mode {
            case .login:
                try await store.login(accountNumber: accountNumber, password: password)
            case .register:
                try await store.register(accountNumber: accountNumber, password: password, nickname: nickname)
            }
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "登录失败，请稍后重试。"
        }
    }

}

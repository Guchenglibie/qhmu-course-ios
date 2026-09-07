import SwiftUI
import UIKit

/// 教务系统登录页（CAS：学号 + 密码 + 验证码）
struct LoginView: View {
    @EnvironmentObject var store: ScheduleStore
    @State private var password = ""
    @State private var captcha = ""
    @FocusState private var focused: Field?

    enum Field { case username, password, captcha }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.gradientTop, Color(.systemBackground)],
                startPoint: .top, endPoint: .center
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    header
                    fields
                    if let err = store.loginFailedMessage {
                        errorText(err)
                    }
                    if let err = store.errorMessage {
                        // 验证码加载失败等错误也会显示出来，不再无限转圈
                        errorText(err)
                    }
                    loginButton
                    tip
                }
                .padding(24)
            }
        }
        .task {
            if store.captchaImage == nil {
                await store.refreshCaptcha()
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Theme.accent, Theme.accent.opacity(0.65)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 96, height: 96)
                    .shadow(color: Theme.accent.opacity(0.3), radius: 14, y: 6)
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 42))
                    .foregroundColor(Theme.onAccent)
            }
            Text("青海民族大学课表")
                .font(.title2.bold())
            Text("登录教务系统后即可实时查询课程表")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.top, 36)
    }

    private var fields: some View {
        VStack(spacing: 12) {
            TextField("学号", text: $store.username)
                .keyboardType(.numberPad)
                .textContentType(.username)
                .focused($focused, equals: .username)
                .fieldContainer()

            SecureField("密码", text: $password)
                .textContentType(.password)
                .focused($focused, equals: .password)
                .fieldContainer()

            HStack(spacing: 12) {
                TextField("验证码", text: $captcha)
                    .keyboardType(.asciiCapable)
                    .focused($focused, equals: .captcha)
                    .onSubmit { submit() }
                    .fieldContainer()

                Button {
                    Task { await store.refreshCaptcha() }
                } label: {
                    Group {
                        if let img = store.captchaImage {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(width: 112, height: 46)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("点击刷新验证码")
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.card)
                .shadow(color: .black.opacity(0.06), radius: 16, y: 5)
        )
    }

    private var loginButton: some View {
        Button {
            submit()
        } label: {
            Group {
                if store.isLoggingIn {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Theme.onAccent)
                } else {
                    Text("登 录")
                        .font(.headline)
                        .foregroundColor(Theme.onAccent)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Theme.accent, Theme.accent.opacity(0.7)],
                        startPoint: .leading, endPoint: .trailing))
            )
            .opacity(canSubmit || store.isLoggingIn ? 1 : 0.45)
        }
        .disabled(!canSubmit || store.isLoggingIn)
    }

    private func errorText(_ msg: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.footnote)
            Text(msg)
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .foregroundColor(.red)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tip: some View {
        VStack(spacing: 6) {
            Text("数据来自青海民族大学教务系统 jwxt.qhmu.edu.cn，账号密码仅发送给学校服务器用于登录。")
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            // 版本标记：装上新包后这里会显示 v2.1，用于确认安装的是哪一版
            Text("v2.1 · 防火墙适配")
                .font(.caption2)
                .foregroundColor(.tertiary)
        }
    }

    private var canSubmit: Bool {
        !store.username.isEmpty && !password.isEmpty && !captcha.isEmpty
    }

    private func submit() {
        guard canSubmit, !store.isLoggingIn else { return }
        focused = nil
        let pwd = password
        let cap = captcha
        captcha = ""
        Task { await store.login(password: pwd, captcha: cap) }
    }
}

/// 输入框统一外观
private extension View {
    func fieldContainer() -> some View {
        self
            .padding(14)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
    }
}

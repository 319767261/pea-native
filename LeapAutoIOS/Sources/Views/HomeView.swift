import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: LeapStore

    @State private var showingPin = false
    @State private var pinInput = ""
    @State private var showingLogout = false

    private var state: VehicleState? { store.state }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    if store.pin.isEmpty { pinBanner }

                    if let error = store.errorText, !error.isEmpty {
                        errorBanner(error)
                    }

                    batteryCard
                    statusCard
                    tireCard
                    controlCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .background(Theme.bg.ignoresSafeArea())
            .refreshable { await store.refreshState() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            pinInput = store.pin
                            showingPin = true
                        } label: {
                            Label("设置控车密码", systemImage: "lock.rotation")
                        }
                        Button(role: .destructive) {
                            showingLogout = true
                        } label: {
                            Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await store.refreshState() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(store.busy)
                }
            }
            .sheet(isPresented: $showingPin) {
                pinSheet
                    .presentationDetents([.height(260)])
                    .presentationDragIndicator(.visible)
            }
            .confirmationDialog("退出后需要重新登录", isPresented: $showingLogout, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) { store.logout() }
                Button("取消", role: .cancel) {}
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Theme.ink.opacity(0.9), in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        withAnimation(.easeOut(duration: 0.25)) { store.toast = nil }
                    }
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.toast)
    }

    // MARK: 顶部

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(store.currentVehicle?.displayName ?? "我的零跑")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 6) {
                    if let car = store.currentVehicle, !car.carType.isEmpty {
                        tag(car.carType)
                    }
                    if let car = store.currentVehicle, car.isRangeExtender {
                        tag("增程")
                    }
                    if let plate = store.currentVehicle?.plate, !plate.isEmpty {
                        Text(plate)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            Spacer()
            if store.busy {
                ProgressView()
            }
        }
        .padding(.top, 4)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Theme.accentSoft, in: Capsule())
    }

    private var pinBanner: some View {
        Button {
            pinInput = ""
            showingPin = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("还没设置控车密码，点这里填入零跑 App 的 4 位操作密码")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Theme.warn)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.danger)
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: 电量

    private var batteryCard: some View {
        Card {
            HStack(spacing: 18) {
                ring

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(rangeText)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ink)
                        Text("km")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.muted)
                    }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(state?.isCharging == true ? Theme.success : Theme.muted.opacity(0.4))
                            .frame(width: 6, height: 6)
                        Text(chargeLine)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                    }

                    HStack(spacing: 14) {
                        metric("总里程", mileageText)
                        if let fuel = state?.fuelRange, fuel > 0 {
                            metric("燃油续航", "\(fuel) km")
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Theme.line, lineWidth: 9)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(Double(state?.soc ?? 0) / 100.0, 0), 1)))
                .stroke(
                    state?.isCharging == true ? Theme.success : Theme.accent,
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(state?.soc ?? 0)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text("%")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(width: 92, height: 92)
    }

    private var rangeText: String {
        guard let range = state?.electricRange else { return "--" }
        return "\(range)"
    }

    private var mileageText: String {
        guard let value = state?.totalMileage else { return "--" }
        return String(format: "%.0f km", value)
    }

    private var chargeLine: String {
        guard let state else { return "正在读取车况…" }
        if state.isCharging {
            if let minutes = state.chargeRemainMinutes, minutes > 0 {
                let hours = minutes / 60
                let mins = minutes % 60
                return hours > 0 ? "充电中 · 约 \(hours) 小时 \(mins) 分充满" : "充电中 · 约 \(mins) 分钟充满"
            }
            return "充电中"
        }
        return state.chargeText
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.muted)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
        }
    }

    // MARK: 状态

    private var statusCard: some View {
        Card {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    statusItem(
                        icon: state?.locked == true ? "lock.fill" : "lock.open.fill",
                        title: "车锁",
                        value: state?.doorText ?? "--",
                        ok: state?.locked == true
                    )
                    divider
                    statusItem(
                        icon: "car.side",
                        title: "车门车窗",
                        value: doorWindowText,
                        ok: (state?.anyDoorOpen != true) && (state?.anyWindowOpen != true)
                    )
                }

                Divider()

                HStack(spacing: 12) {
                    statusItem(
                        icon: "snowflake",
                        title: "空调",
                        value: acText,
                        ok: state?.acOn == true
                    )
                    divider
                    statusItem(
                        icon: "thermometer.medium",
                        title: "车内温度",
                        value: tempText,
                        ok: true
                    )
                }
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(width: 0.7, height: 30)
    }

    private func statusItem(icon: String, title: String, value: String, ok: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ok ? Theme.accent : Theme.muted)
                .frame(width: 30, height: 30)
                .background((ok ? Theme.accent : Theme.muted).opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.muted)
                Text(value)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var doorWindowText: String {
        guard let state else { return "--" }
        if state.anyDoorOpen == true { return "有车门未关" }
        if state.anyWindowOpen == true { return "车窗未关" }
        return "全部关闭"
    }

    private var acText: String {
        guard let state else { return "--" }
        guard state.acOn == true else { return "已关闭" }
        if let temp = state.acTemp {
            return String(format: "%.0f°C", temp)
        }
        return "运行中"
    }

    private var tempText: String {
        guard let value = state?.interiorTemp else { return "--" }
        return String(format: "%.1f°C", value)
    }

    // MARK: 胎压

    private var tireCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("胎压")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted)

                HStack(spacing: 10) {
                    tire("左前", index: 0)
                    tire("右前", index: 1)
                    tire("左后", index: 2)
                    tire("右后", index: 3)
                }
            }
        }
    }

    private func tire(_ title: String, index: Int) -> some View {
        let pressure: Double? = state?.tires[safe: index] ?? nil
        let alarm: Int? = state?.tireAlarms[safe: index] ?? nil
        let bad = (alarm ?? 0) != 0 || (pressure.map { $0 < 1.9 || $0 > 2.9 } ?? false)
        return VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.muted)
            Text(pressure.map { String(format: "%.1f", $0) } ?? "--")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(bad ? Theme.danger : Theme.ink)
            Text("bar")
                .font(.system(size: 9))
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background((bad ? Theme.danger : Theme.accent).opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: 控制

    private var controlCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("远程控制")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                    controlButton("上锁", "lock.fill") {
                        _ = await store.send(.lock())
                    }
                    controlButton("解锁", "lock.open.fill") {
                        _ = await store.send(.unlock())
                    }
                    controlButton("鸣笛", "speaker.wave.2.fill") {
                        _ = await store.send(.horn())
                    }
                    controlButton("后备箱", "shippingbox") {
                        _ = await store.send(.trunk(open: true))
                    }
                    controlButton("空调开", "snowflake") {
                        _ = await store.send(.ac(on: true))
                    }
                    controlButton("空调关", "snowflake.slash") {
                        _ = await store.send(.ac(on: false))
                    }
                    controlButton("极速降温", "wind") {
                        _ = await store.send(.quickCool())
                    }
                    controlButton("车窗全关", "arrow.down.to.line") {
                        _ = await store.send(.window(.close))
                    }
                }
                .disabled(store.busy)

                Text("所有指令都需要控车密码，部分功能是否可用取决于车型配置。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func controlButton(_ title: String, _ icon: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Theme.accentSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 控车密码

    private var pinSheet: some View {
        VStack(spacing: 16) {
            Text("控车密码")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink)

            Text("填零跑 App 里设置的 4 位操作密码，只存在本机，用来加密控车指令。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            TextField("4 位数字", text: $pinInput)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .padding(.vertical, 12)
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: pinInput) { _, new in
                    let digits = String(new.filter(\.isNumber).prefix(4))
                    if digits != new { pinInput = digits }
                }

            Button("保存") {
                store.setPin(pinInput)
                showingPin = false
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(pinInput.count != 4)
            .opacity(pinInput.count == 4 ? 1 : 0.55)

            Spacer(minLength: 0)
        }
        .padding(20)
        .background(Theme.bg.ignoresSafeArea())
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

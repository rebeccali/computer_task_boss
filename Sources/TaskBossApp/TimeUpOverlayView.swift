import SwiftUI

struct TimeUpOverlayView: View {
    let taskTitle: String
    let isPersistentTask: Bool
    let past7DaysSummary: String?
    let chimeMutedByDND: Bool
    let onMarkDone: () -> Void
    let onSnooze: (Int) -> Void
    let onSwitchTask: () -> Void
    let onDismiss: () -> Void

    @State private var pulse = false

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .fullScreenUI, blendingMode: .behindWindow)
                .ignoresSafeArea()
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }

            VStack(spacing: 24) {
                // Animated halo bell badge
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.18))
                        .frame(width: 96, height: 96)
                        .scaleEffect(pulse ? 1.12 : 0.94)
                        .animation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true), value: pulse)

                    Circle()
                        .fill(Color.accentColor.opacity(0.26))
                        .frame(width: 72, height: 72)

                    Image(systemName: "bell.and.waves.left.and.right.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(spacing: 8) {
                    Text("Time's Up")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text(taskTitle)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 12)

                    if let past7DaysSummary {
                        Text("\(past7DaysSummary) in the past 7 days")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                            .padding(.top, 2)
                    }

                    if chimeMutedByDND {
                        Label("Chime silenced (Do Not Disturb active)", systemImage: "moon.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }

                VStack(spacing: 12) {
                    if isPersistentTask {
                        Button(action: onSwitchTask) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text("Switch Task")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(Color.accentColor)
                            )
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button(action: onMarkDone) {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                Text("Mark Done & Pick Next Task")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(Color.green)
                            )
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 12) {
                        Button {
                            onSnooze(10)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath")
                                Text("Snooze 10 min")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.16))
                            )
                            .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)

                        Button {
                            onSnooze(30)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath")
                                Text("Snooze 30 min")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.16))
                            )
                            .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 16) {
                        if !isPersistentTask {
                            Button(action: onSwitchTask) {
                                Label("Switch Task", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }

                        Button(action: onDismiss) {
                            Text("Dismiss")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(32)
            .frame(width: 480)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.4), radius: 40, y: 20)
        }
        .onExitCommand {
            onDismiss()
        }
        .onAppear {
            pulse = true
        }
    }
}

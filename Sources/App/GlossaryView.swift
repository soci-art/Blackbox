import SwiftUI

/// 「这些编号是什么意思」——一份能从头读到尾的对照表。
struct GlossaryView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    group("事故编号", note: "每份报告第一行的 bug_type，决定它被归到崩溃、内存还是卡死。",
                          notes: LogCode.incidents)
                    group("异常类型", note: "崩溃报告里 exception.type，说明进程是怎么被打断的。",
                          notes: LogCode.exceptions)
                    group("信号", note: "操作系统发给进程的退出信号，括号里是编号。",
                          notes: LogCode.signals)
                    group("谁下的手", note: "termination.namespace，写下终止原因的那一方。",
                          notes: LogCode.terminations)
                    Spacer(minLength: 40)
                }
                .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 24)
            }
            .scrollIndicators(.hidden)

            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Skin.inkSoft)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Skin.wash))
                }
                .buttonStyle(TouchButtonStyle())
                .padding(.trailing, Metric.margin)
                .padding(.top, 14)
                .accessibilityLabel("关闭")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("编号说明")
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
            Text("「分析数据」里的报告没有一句人话，全是代号。下面这些是它们的意思。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 40)
        }
        .padding(.bottom, 18)
    }

    private func group(_ title: String, note: String, notes: [LogCode.Note]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 16)
            Text(note)
                .font(Type.text(12))
                .foregroundStyle(Skin.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
                .padding(.bottom, 4)

            ForEach(notes) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.id)
                        .font(Type.mono(11.5, .medium))
                        .foregroundStyle(Skin.ink)
                    Text(item.meaning)
                        .font(Type.text(12.5))
                        .foregroundStyle(Skin.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 9)
                Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
            }
        }
    }
}

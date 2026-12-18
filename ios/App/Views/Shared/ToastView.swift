import SwiftUI

struct ToastView: View {
    let message: String
    @Binding var isShowing: Bool

    var body: some View {
        if isShowing {
            VStack {
                Spacer()

                Text(message)
                    .font(.system(size: DS.Toast.simpleFontSize))
                    .foregroundColor(.white)
                    .padding(.horizontal, DS.Toast.horizontalPadding)
                    .padding(.vertical, DS.Toast.simpleVerticalPadding)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Toast.simpleCornerRadius)
                            .fill(DS.Toast.simpleBackground)
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut(duration: DS.Duration.toastTransition), value: isShowing)
                    .padding(.bottom, DS.Toast.simpleBottomOffset)
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    withAnimation {
                        isShowing = false
                    }
                }
            }
        }
    }
}

// Toast를 쉽게 사용할 수 있도록 하는 ViewModifier
struct ToastModifier: ViewModifier {
    let message: String
    @Binding var isShowing: Bool

    func body(content: Content) -> some View {
        ZStack {
            content
            ToastView(message: message, isShowing: $isShowing)
        }
    }
}

extension View {
    func toast(message: String, isShowing: Binding<Bool>) -> some View {
        modifier(ToastModifier(message: message, isShowing: isShowing))
    }
}

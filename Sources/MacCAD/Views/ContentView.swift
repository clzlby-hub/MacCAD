import SwiftUI

struct ContentView: View {
    @Bindable var vm: WorkspaceViewModel

    var body: some View {
        Group {
            if vm.isShowingWelcome {
                WelcomeView(vm: vm)
            } else {
                StudioWorkspaceView(vm: vm)
            }
        }
        .preferredColorScheme(vm.appAppearance.colorScheme)
        .background(WindowConfigurator(isWelcome: vm.isShowingWelcome, appearance: vm.appAppearance))
    }
}

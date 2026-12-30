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
        .background(WindowConfigurator(isWelcome: vm.isShowingWelcome))
    }
}

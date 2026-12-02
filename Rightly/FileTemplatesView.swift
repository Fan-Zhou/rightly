import SwiftUI

struct FileTemplatesView: View {
    @ObservedObject var model: HostWorkbenchModel

    var body: some View {
        List(model.config?.fileTemplates ?? []) { template in
            Label {
                Text(verbatim: "\(template.name).\(template.extension)")
            } icon: {
                Image(systemName: "doc")
            }
        }
    }
}


import SwiftUI

struct ErrorMessageView: View {
    
    let text: Text
    
    var body: some View {
        text
            .font(.caption)
            .foregroundColor(AppColors.error)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.errorBackground)
            .cornerRadius(AppRadius.small)
    }
}

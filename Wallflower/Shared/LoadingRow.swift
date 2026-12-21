//
//  LoadingRow.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 10/07/2020.
//

import SwiftUI

struct LoadingRow: View {
    let text: String?
    
    var body: some View {
        HStack {
            Spacer()
            if let text = text {
                ProgressView(text)
            } else {
                ProgressView()
            }
            Spacer()
        }
    }
}

/// Shown where content couldn't be loaded: what went wrong, and a way to try again.
struct ErrorRow: View {
    let message: String
    var retry: (() -> Void)?
    
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry = retry {
                    Button("Try Again", action: retry)
                }
            }
            Spacer()
        }
        .padding(.vertical, 8)
    }
}

struct LoadingRow_Previews: PreviewProvider {
    static var previews: some View {
        LoadingRow(text: nil)
    }
}

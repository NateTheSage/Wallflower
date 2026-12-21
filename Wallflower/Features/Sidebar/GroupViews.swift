//
//  GroupViews.swift
//  Wallflower
//
//  Groups of subreddits, kept on this Mac, in place of Reddit's multireddits.
//

import SwiftUI
import Backend

/// Menu items that add `subreddit` to a group or take it out, with a tick on the groups it's
/// in. `onNewGroup` is called for "New Group…", so the caller can ask for a name.
struct GroupMenuItems: View {
    let subreddit: String
    var onNewGroup: () -> Void
    @ObservedObject private var library = LocalLibrary.shared

    var body: some View {
        ForEach(library.groups) { group in
            let isMember = group.subreddits.contains { $0.lowercased() == subreddit.lowercased() }
            Button {
                if isMember {
                    library.remove(subreddit, fromGroup: group.id)
                } else {
                    library.add(subreddit, toGroup: group.id)
                }
            } label: {
                if isMember {
                    Label(group.name, systemImage: "checkmark")
                } else {
                    Text(group.name)
                }
            }
        }
        if !library.groups.isEmpty {
            Divider()
        }
        Button("New Group…", action: onNewGroup)
    }
}

/// A button with a menu of groups for `subreddit`.
struct GroupMenu: View {
    let subreddit: String
    @ObservedObject private var library = LocalLibrary.shared
    @State private var isNamingGroup = false

    var body: some View {
        Menu {
            GroupMenuItems(subreddit: subreddit) {
                isNamingGroup = true
            }
        } label: {
            Image(systemName: "folder.badge.plus")
        }
        .menuStyle(BorderlessButtonMenuStyle())
        .fixedSize()
        .help("Add r/\(subreddit) to a group")
        .sheet(isPresented: $isNamingGroup) {
            GroupNameSheet(title: "New Group", confirmTitle: "Create", name: "") { name in
                library.createGroup(named: name, subreddits: [subreddit])
            }
        }
    }
}

/// Asks for a group's name.
struct GroupNameSheet: View {
    let title: String
    let confirmTitle: String
    @State var name: String
    var onConfirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            TextField("Group name", text: $name)
                .frame(width: 260)
                .onSubmit(confirm)
            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: confirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty)
            }
        }
        .padding(20)
    }

    private func confirm() {
        guard !trimmedName.isEmpty else { return }
        onConfirm(trimmedName)
        dismiss()
    }
}

// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3FileSystem
public import Quake3VM

extension GameClient {
    /// The game's files, which `exec` reads and `path` lists.
    public var fileSystem: GameFileSystem { files }

    /// The client itself, for the methods of the command protocols that are marked `mutating`.
    ///
    /// Those protocols suit structures as well as this class; a class's `self` can't be passed to a mutating
    /// method, but this property, whose setter does nothing, can. The object is the same either way.
    var shell: GameClient {
        get { self }
        set {}
    }

    /// Returns the profile of the module being profiled; the client profiles none.
    ///
    /// - Returns: `nil`.
    public func takeMachineProfile() -> VMProfile? { nil }
}

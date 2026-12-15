// SPDX-License-Identifier: GPL-2.0-or-later

/// A system call that the user interface makes of the client (`uiImport_t`, `ui_public.h`).
///
/// The raw value is the call's number; the description of each case lists its arguments in order. These are the
/// calls below 100. From 100 on come the calls that every module has (`SharedSystemCall`). ``UserInterfaceBridge``
/// asks `SharedSystemCall` first, then this type, and switches over it with no default, so a call that is added here
/// must be handled there.
///
/// ```swift
/// guard let call = UserInterfaceImport(rawValue: number) else { throw .host(.drop("Bad UI system trap: \(number)")) }
/// ```
enum UserInterfaceImport: Int32, CaseIterable, Sendable {
    /// Stops the level with a message: the message.
    case error = 0

    /// Prints text on the console: the text.
    case print = 1

    /// Gives the engine's clock in milliseconds.
    case milliseconds = 2

    /// Sets a variable: the name and the value.
    case setVariable = 3

    /// Gives a variable's value as a float's bits: the name.
    case variableValue = 4

    /// Copies a variable's value into a buffer: the name, the buffer and its size.
    case variableText = 5

    /// Sets a variable to a number: the name and the number.
    case setVariableValue = 6

    /// Puts a variable back to its default value: the name.
    case resetVariable = 7

    /// Creates a variable if there is none: the name, the value and the flags.
    case createVariable = 8

    /// Copies the information string of the variables with a flag: the flag, the buffer and its size.
    case variableInformation = 9

    /// Gives the number of words of the command being run.
    case argumentCount = 10

    /// Copies a word of the command being run into a buffer: its number, the buffer and its size.
    case argument = 11

    /// Runs or queues console text: when, and the text.
    case executeText = 12

    /// Opens a file: the path, where to put the handle and the mode. Gives the file's length.
    case openFile = 13

    /// Reads from a file: the buffer, the number of bytes and the handle.
    case readFile = 14

    /// Writes to a file: the bytes, their number and the handle.
    case writeFile = 15

    /// Closes a file: the handle.
    case closeFile = 16

    /// Lists the files of a folder: the folder, the extension, the buffer and its size. Gives the count.
    case listFiles = 17

    /// Gives the handle of a model: the path.
    case registerModel = 18

    /// Gives the handle of a skin: the path.
    case registerSkin = 19

    /// Gives the handle of a shader without mipmaps: the name.
    case registerShaderWithoutMipmaps = 20

    /// Starts a new scene.
    case clearScene = 21

    /// Adds an entity to the scene: the entity.
    case addEntity = 22

    /// Adds a polygon to the scene: the shader, the number of vertices and the vertices.
    case addPolygon = 23

    /// Adds a light to the scene: the origin, the intensity and the colour.
    case addLight = 24

    /// Draws the scene: the view.
    case renderScene = 25

    /// Sets the colour of the pictures drawn after: the colour or 0 for white.
    case setColour = 26

    /// Draws a picture: its place and size, its corners in the shader and the shader.
    case drawStretchPicture = 27

    /// Draws a frame at once.
    case updateScreen = 28

    /// Gives a tag's place between two frames of a model: the result, the model, the frames, the fraction and the tag's
    /// name.
    case interpolateTag = 29

    /// Asks for a collision model of a file, which id's client never answers (`UI_CM_LOADMODEL`).
    case loadModel = 30

    /// Gives the handle of a sound: the path and whether it is compressed.
    case registerSound = 31

    /// Plays a sound with no place: the sound and the channel.
    case startLocalSound = 32

    /// Copies a key's name: the key, the buffer and its size.
    case keyName = 33

    /// Copies a key's command: the key, the buffer and its size.
    case keyBinding = 34

    /// Binds a key: the key and the command.
    case setKeyBinding = 35

    /// Gives whether a key is down: the key.
    case isKeyDown = 36

    /// Gives whether typing replaces characters.
    case isOverstriking = 37

    /// Sets whether typing replaces characters: the setting.
    case setOverstriking = 38

    /// Lets every key up.
    case clearKeyStates = 39

    /// Gives who gets the keys.
    case keyCatchers = 40

    /// Sets who gets the keys: the catchers.
    case setKeyCatchers = 41

    /// Copies the clipboard's text: the buffer and its size.
    case clipboard = 42

    /// Copies what the renderer can do: the buffer.
    case rendererConfiguration = 43

    /// Copies the connection's state for the menus: the buffer.
    case clientState = 44

    /// Copies a configuration string: its number, the buffer and its size. Gives whether it fitted.
    case configurationString = 45

    /// Gives the number of pings waiting for an answer.
    case pingQueueCount = 46

    /// Forgets a ping: its number.
    case clearPing = 47

    /// Copies a ping's address and time: its number, the buffer, its size and where to put the time.
    case ping = 48

    /// Copies a ping's answer: its number, the buffer and its size.
    case pingInformation = 49

    /// Creates a variable and fills the module's copy: the copy, the name, the default value and the flags.
    case registerVariable = 50

    /// Refreshes the module's copy of a variable when the variable changed: the copy.
    case updateVariable = 51

    /// Gives the room left on the hunk.
    case memoryRemaining = 52

    /// Copies the CD key: the buffer and its size.
    case cdKey = 53

    /// Saves the CD key: the key.
    case setCDKey = 54

    /// Fills the glyphs of a font: the name, the size and the buffer.
    case registerFont = 55

    /// Gives the bounds of a model: the handle and where to put the corners.
    case modelBounds = 56

    /// Adds a definition to the script parser (`botlib`): the text.
    case addGlobalDefine = 57

    /// Opens a script for the parser: the path.
    case loadSource = 58

    /// Closes a script of the parser: the handle.
    case freeSource = 59

    /// Reads a token of a script: the handle and the token.
    case readToken = 60

    /// Gives where a script's parser is: the handle, the file name and the line.
    case sourceFileAndLine = 61

    /// Stops the music.
    case stopBackgroundTrack = 62

    /// Starts the music: the introduction and the loop.
    case startBackgroundTrack = 63

    /// Fills a date with the clock's: the date. Gives the seconds since 1970.
    case realTime = 64

    /// Gives the number of servers in a list: the list.
    case serverCount = 65

    /// Copies a server's address: the list, the server, the buffer and its size.
    case serverAddress = 66

    /// Copies a server's information: the list, the server, the buffer and its size.
    case serverInformation = 67

    /// Shows or hides a server of a list: the list, the server and whether it is shown.
    case markServerVisible = 68

    /// Pings the shown servers of a list: the list. Gives whether pings are still waiting.
    case updateVisiblePings = 69

    /// Forgets the pings of a list: the list.
    case resetPings = 70

    /// Reads the saved server lists.
    case loadCachedServers = 71

    /// Writes the server lists.
    case saveCachedServers = 72

    /// Adds a favourite server: the list, the name and the address. Gives 1 when added.
    case addServer = 73

    /// Removes a favourite server: the list and the address.
    case removeServer = 74

    /// Starts a cinematic: the name, its place and size and the flags.
    case playCinematic = 75

    /// Stops a cinematic: the handle.
    case stopCinematic = 76

    /// Moves a cinematic on: the handle.
    case runCinematic = 77

    /// Draws a cinematic: the handle.
    case drawCinematic = 78

    /// Moves a cinematic: the handle, its place and size.
    case setCinematicExtents = 79

    /// Replaces a shader with another: the old name, the new name and the time offset.
    case remapShader = 80

    /// Checks a CD key: the key and its checksum.
    case verifyCDKey = 81

    /// Asks a server for its status: the address, the buffer and its size.
    case serverStatus = 82

    /// Gives a server's ping: the list and the server.
    case serverPing = 83

    /// Gives whether a server of a list is shown: the list and the server.
    case isServerVisible = 84

    /// Compares two servers for sorting: the list, the key, the direction and the two servers.
    case compareServers = 85

    /// Moves in a file: the handle, the offset and where from.
    case seekFile = 86

    /// Sets PunkBuster's state, which this client doesn't have: the state.
    case setPunkBusterStatus = 87
}

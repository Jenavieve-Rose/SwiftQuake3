// SPDX-License-Identifier: GPL-2.0-or-later

/// A system call that the cgame makes of the client (`cgameImport_t`, `cg_public.h`).
///
/// The raw value is the call's number; the description of each case lists its arguments in order. These are the
/// calls below 100. From 100 on come the calls that every module has (`SharedSystemCall`). ``ClientGameBridge`` asks
/// `SharedSystemCall` first, then this type, and switches over it with no default, so a call that is added here must
/// be handled there.
///
/// ```swift
/// guard let call = ClientGameImport(rawValue: number) else { throw .host(.drop("Bad cgame system trap: \(number)")) }
/// ```
enum ClientGameImport: Int32, CaseIterable, Sendable {
    /// Prints text on the console: the text.
    case print = 0

    /// Stops the level with a message: the message.
    case error = 1

    /// Gives the engine's clock in milliseconds.
    case milliseconds = 2

    /// Creates a variable and fills the module's copy: the copy, the name, the default value and the flags.
    case registerVariable = 3

    /// Refreshes the module's copy of a variable when the variable changed: the copy.
    case updateVariable = 4

    /// Sets a variable: the name and the value.
    case setVariable = 5

    /// Copies a variable's value into a buffer: the name, the buffer and its size.
    case variableText = 6

    /// Gives the number of words of the command being run.
    case argumentCount = 7

    /// Copies a word of the command being run into a buffer: its number, the buffer and its size.
    case argument = 8

    /// Copies the words of the command after the first into a buffer: the buffer and its size.
    case argumentsText = 9

    /// Opens a file: the path, where to put the handle and the mode. Gives the file's length.
    case openFile = 10

    /// Reads from a file: the buffer, the number of bytes and the handle.
    case readFile = 11

    /// Writes to a file: the bytes, their number and the handle.
    case writeFile = 12

    /// Closes a file: the handle.
    case closeFile = 13

    /// Adds text to the command buffer: the text.
    case addConsoleCommand = 14

    /// Adds a console command that the module runs: the name.
    case addCommand = 15

    /// Sends a reliable command to the server: the text.
    case sendClientCommand = 16

    /// Draws a frame at once, while the level loads.
    case updateScreen = 17

    /// Loads the collision map: the path.
    case loadMap = 18

    /// Gives the number of models of the map, the world included.
    case inlineModelCount = 19

    /// Gives the handle of a model of the map: its number.
    case inlineModel = 20

    /// Asks for a collision model of a file, which id's client never answers (`CG_CM_LOADMODEL`).
    case loadModel = 21

    /// Gives the handle of the temporary box: its least and greatest corners.
    case temporaryBox = 22

    /// Gives the contents at a point: the point and the model.
    case pointContents = 23

    /// Gives the contents at a point of a placed model: the point, the model, its origin and its angles.
    case transformedPointContents = 24

    /// Traces a box: the result, the start, the box's corners, the end, the model and the mask.
    case boxTrace = 25

    /// Traces a box through a placed model: as ``boxTrace``, then the model's origin and angles.
    case transformedBoxTrace = 26

    /// Projects a polygon onto the world for a mark: the points' count, the points, the projection, the room for
    /// points, the points, the room for fragments and the fragments.
    case markFragments = 27

    /// Plays a sound: the origin or 0, the entity, the channel and the sound.
    case startSound = 28

    /// Plays a sound with no place: the sound and the channel.
    case startLocalSound = 29

    /// Stops the looping sounds of the last frame: whether to stop them at once.
    case clearLoopingSounds = 30

    /// Adds a looping sound for this frame: the entity, the origin, the velocity and the sound.
    case addLoopingSound = 31

    /// Moves an entity's sounds: the entity and the origin.
    case updateEntityPosition = 32

    /// Puts the listener: the entity, the origin, the axis and whether it is under water.
    case respatialize = 33

    /// Gives the handle of a sound: the path and whether it is compressed.
    case registerSound = 34

    /// Starts the music: the introduction and the loop.
    case startBackgroundTrack = 35

    /// Loads the map into the renderer: the path.
    case loadWorld = 36

    /// Gives the handle of a model: the path.
    case registerModel = 37

    /// Gives the handle of a skin: the path.
    case registerSkin = 38

    /// Gives the handle of a shader with mipmaps: the name.
    case registerShader = 39

    /// Starts a new scene.
    case clearScene = 40

    /// Adds an entity to the scene: the entity.
    case addEntity = 41

    /// Adds a polygon to the scene: the shader, the number of vertices and the vertices.
    case addPolygon = 42

    /// Adds a light to the scene: the origin, the intensity and the colour.
    case addLight = 43

    /// Draws the scene: the view.
    case renderScene = 44

    /// Sets the colour of the pictures drawn after: the colour or 0 for white.
    case setColour = 45

    /// Draws a picture: its place and size, its corners in the shader and the shader.
    case drawStretchPicture = 46

    /// Gives the bounds of a model: the handle and where to put the corners.
    case modelBounds = 47

    /// Gives a tag's place between two frames of a model: the result, the model, the frames, the fraction and the tag's
    /// name.
    case interpolateTag = 48

    /// Copies what the renderer can do: the buffer.
    case rendererConfiguration = 49

    /// Copies the configuration strings: the buffer.
    case gameState = 50

    /// Gives the number and time of the latest snapshot: where to put them.
    case currentSnapshotNumber = 51

    /// Copies a snapshot: its number and the buffer. Gives whether it is still kept.
    case snapshot = 52

    /// Makes a server command the current command: its number. Gives whether the cgame should run it.
    case serverCommand = 53

    /// Gives the number of the last command made.
    case currentCommandNumber = 54

    /// Copies a command: its number and the buffer. Gives whether it is still kept.
    case userCommand = 55

    /// Sets the weapon the commands carry and the mouse's scale: the weapon and the scale.
    case setUserCommandValue = 56

    /// Gives the handle of a shader without mipmaps: the name.
    case registerShaderWithoutMipmaps = 57

    /// Gives the room left on the hunk.
    case memoryRemaining = 58

    /// Fills the glyphs of a font: the name, the size and the buffer. It goes on to clear the scene, as id's does.
    case registerFont = 59

    /// Gives whether a key is down: the key.
    case isKeyDown = 60

    /// Gives who gets the keys.
    case keyCatchers = 61

    /// Sets who gets the keys: the catchers.
    case setKeyCatchers = 62

    /// Gives the first key bound to a command: the command.
    case keyBoundTo = 63

    /// Adds a definition to the script parser (`botlib`): the text.
    case addGlobalDefine = 64

    /// Opens a script for the parser: the path.
    case loadSource = 65

    /// Closes a script of the parser: the handle.
    case freeSource = 66

    /// Reads a token of a script: the handle and the token.
    case readToken = 67

    /// Gives where a script's parser is: the handle, the file name and the line.
    case sourceFileAndLine = 68

    /// Stops the music.
    case stopBackgroundTrack = 69

    /// Fills a date with the clock's: the date. Gives the seconds since 1970.
    case realTime = 70

    /// Rounds a vector's numbers to whole ones: the vector.
    case snapVector = 71

    /// Removes a console command: the name.
    case removeCommand = 72

    /// Gives the light at a point: the point and where to put the ambient and directed light and the direction.
    case lightForPoint = 73

    /// Starts a cinematic: the name, its place and size and the flags.
    case playCinematic = 74

    /// Stops a cinematic: the handle.
    case stopCinematic = 75

    /// Moves a cinematic on: the handle.
    case runCinematic = 76

    /// Draws a cinematic: the handle.
    case drawCinematic = 77

    /// Moves a cinematic: the handle, its place and size.
    case setCinematicExtents = 78

    /// Replaces a shader with another: the old name, the new name and the time offset.
    case remapShader = 79

    /// Adds a looping sound that has a place: as ``addLoopingSound``.
    case addRealLoopingSound = 80

    /// Stops an entity's looping sound: the entity.
    case stopLoopingSound = 81

    /// Gives the handle of the temporary capsule: its least and greatest corners.
    case temporaryCapsule = 82

    /// Traces a capsule: as ``boxTrace``.
    case capsuleTrace = 83

    /// Traces a capsule through a placed model: as ``transformedBoxTrace``.
    case transformedCapsuleTrace = 84

    /// Adds a light that only adds to the scene: as ``addLight``.
    case addAdditiveLight = 85

    /// Copies the next token of the map's entities: the buffer and its size. Gives whether there was one.
    case entityToken = 86

    /// Adds polygons to the scene: the shader, the vertices of each, the vertices and the number of polygons.
    case addPolygons = 87

    /// Gives whether one point can see the other through the map's clusters: the points.
    case isInPotentiallyVisibleSet = 88

    /// Moves in a file: the handle, the offset and where from.
    case seekFile = 89
}

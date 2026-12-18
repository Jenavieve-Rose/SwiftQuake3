// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_init.c` (`ri.CIN_PlayCinematic`,
// `ri.CIN_RunCinematic` and `ri.CIN_UploadCinematic` in the renderer's imports) and `tr_shade.c`
// (`R_BindAnimatedImage`).
import Quake3Client
import Quake3Foundation

extension MetalSceneRenderer {
    /// Gives the video stages of materials the client's films (the film calls of `refimport_t`).
    ///
    /// A material's `videoMap` stage starts its film when it is registered and runs it each time it is drawn,
    /// as id's renderer does through `ri.CIN_PlayCinematic` and `R_BindAnimatedImage`. Both calls happen on the
    /// client's actor: registration in ``beginRegistration()`` and drawing in ``endFrame()``, so the client is
    /// reached directly. The renderer holds the client weakly, as ``attach(to:)`` does. An error the client raises
    /// (all sixteen film slots in use, as `CIN_HandleForVideo` drops) is kept for ``takeError()``, as the
    /// renderer's own are. Once a film has started, ``hasShaderFilms`` keeps frames planned on the client's actor.
    ///
    /// ```swift
    /// connectFilms(to: client)
    /// ```
    ///
    /// - Parameter client: The client whose films the stages play.
    func connectFilms(to client: GameClient) {
        startCinematic = { [weak self, weak client] name in
            guard let client else { return nil }
            do throws(EngineError) {
                let film = try client.startShaderCinematic(name)
                if film != nil { self?.hasShaderFilms = true }
                return film
            } catch {
                self?.pendingError = error
                return nil
            }
        }
        runCinematic = { [weak self, weak client] film in
            guard let client else { return nil }
            do throws(EngineError) {
                guard let picture = try client.runShaderCinematic(film) else { return nil }
                return CinematicFrame(
                    columns: picture.columns, rows: picture.rows, pixels: picture.pixels, client: picture.client,
                    isDirty: picture.isDirty)
            } catch {
                self?.pendingError = error
                return nil
            }
        }
    }
}

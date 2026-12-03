# Third-party notices

## minecraft-server-updater-for656

This project is based on
[minecraft-server-updater-for656](https://github.com/Zack88604/minecraft-server-updater-for656)
by Zack88604. The updater GUI contract, Java-helper integration model, original
JavaFX view implementation, stylesheet, and image resources were adapted from
that project under its MIT License.

Copyright (c) 2026 Zack88604. See [LICENSE](LICENSE). The interface itself also
credits the UI redesign to Eternity_Riguru.

## OpenJFX

Each complete platform archive embeds these OpenJFX 21.0.4 runtime modules
obtained from Maven Central, using its own platform classifier:

- `org.openjfx:javafx-base:21.0.4:<classifier>`
- `org.openjfx:javafx-graphics:21.0.4:<classifier>`
- `org.openjfx:javafx-controls:21.0.4:<classifier>`

The classifiers are `win` (Windows x64), `linux` (Linux x64), `mac` (macOS x64),
and `mac-aarch64` (macOS ARM64). Dependencies are downloaded into the local,
Git-ignored `lib/javafx/` cache when missing and checked against pinned SHA-256
hashes in `build.ps1`; binary dependencies are not stored in the source repository.
The shared-runtime archive uses the host's JavaFX modules.

OpenJFX is licensed under the GNU General Public License, version 2, with the
Classpath Exception. Copies of the relevant license materials are included in
`licenses/openjfx/` in the source tree and `META-INF/licenses/openjfx/` in the
built preset JAR.

- Project: https://github.com/openjdk/jfx
- License source: https://github.com/openjdk/jfx/blob/jfx21.0.4/LICENSE
- Corresponding source tag: https://github.com/openjdk/jfx/tree/jfx21.0.4
- Maven artifacts: https://repo.maven.apache.org/maven2/org/openjfx/

## Trademarks

Minecraft is a trademark of Microsoft Corporation. Java and JavaFX are
trademarks or registered trademarks of Oracle and/or its affiliates. This
project is not affiliated with, endorsed by, or sponsored by Microsoft,
Mojang Studios, Oracle, or the OpenJDK project.

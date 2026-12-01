#!/usr/bin/env bash
# Shared Swift compiler helper: automatically applies a non-invasive VFS overlay
# when macOS CommandLineTools ships duplicate SwiftBridging modulemaps.

setup_swift_flags() {
    SWIFT_EXTRA_FLAGS=()
    SWIFT_VFS_DIR=""
    local clt_swift_inc="/Library/Developer/CommandLineTools/usr/include/swift"
    if [[ -f "${clt_swift_inc}/module.modulemap" && -f "${clt_swift_inc}/bridging.modulemap" ]]; then
        SWIFT_VFS_DIR="$(mktemp -d "${TMPDIR:-/tmp}/taskboss-vfs.XXXXXX")"
        printf '// empty override for duplicate SwiftBridging modulemap\n' > "${SWIFT_VFS_DIR}/empty.modulemap"
        cat > "${SWIFT_VFS_DIR}/vfs.yaml" <<EOF
version: 0
roots:
  - name: "${clt_swift_inc}"
    type: directory
    contents:
      - name: "bridging.modulemap"
        type: file
        external-contents: "${SWIFT_VFS_DIR}/empty.modulemap"
EOF
        SWIFT_EXTRA_FLAGS+=(
            -vfsoverlay "${SWIFT_VFS_DIR}/vfs.yaml"
            -Xcc -ivfsoverlay -Xcc "${SWIFT_VFS_DIR}/vfs.yaml"
            -module-cache-path "${SWIFT_VFS_DIR}/modcache"
        )
    fi
}

cleanup_swift_vfs() {
    if [[ -n "${SWIFT_VFS_DIR:-}" && -d "${SWIFT_VFS_DIR}" ]]; then
        rm -rf "${SWIFT_VFS_DIR}"
    fi
}

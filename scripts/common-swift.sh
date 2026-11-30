#!/usr/bin/env bash
# Shared Swift compiler helper: automatically applies a non-invasive VFS overlay
# when macOS CommandLineTools ships duplicate SwiftBridging modulemaps.

setup_swift_flags() {
    SWIFT_EXTRA_FLAGS=()
    local clt_swift_inc="/Library/Developer/CommandLineTools/usr/include/swift"
    if [[ -f "${clt_swift_inc}/module.modulemap" && -f "${clt_swift_inc}/bridging.modulemap" ]]; then
        local vfs_dir="${TMPDIR:-/tmp}/taskboss-swift-vfs"
        mkdir -p "${vfs_dir}"
        printf '// empty override for duplicate SwiftBridging modulemap\n' > "${vfs_dir}/empty.modulemap"
        cat > "${vfs_dir}/vfs.yaml" <<EOF
version: 0
roots:
  - name: "${clt_swift_inc}"
    type: directory
    contents:
      - name: "bridging.modulemap"
        type: file
        external-contents: "${vfs_dir}/empty.modulemap"
EOF
        SWIFT_EXTRA_FLAGS+=(
            -vfsoverlay "${vfs_dir}/vfs.yaml"
            -Xcc -ivfsoverlay -Xcc "${vfs_dir}/vfs.yaml"
            -module-cache-path "${vfs_dir}/modcache"
        )
    fi
}

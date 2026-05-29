#!/usr/bin/env bash
#
# cmux-extensions installer.
#
#   curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- quick-markdown
#   curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall quick-markdown
#
# Installs a cmux extension: copies its scripts into ~/.config/cmux/scripts and
# merges its actions/shortcuts fragment into ~/.config/cmux/cmux.json using a
# comment-preserving marker-block merger, then runs `cmux reload-config`.
# Creates a timestamped backup and rolls back on any validation/reload failure.
set -euo pipefail

die() {
    printf 'cmux-extensions: %s\n' "$*" >&2
    exit 1
}
warn() {
    printf 'cmux-extensions: warning: %s\n' "$*" >&2
}
note() {
    printf 'cmux-extensions: %s\n' "$*" >&2
}

usage() {
    cat <<'USAGE'
Usage: install.sh [options] <extension-id-or-alias>
       install.sh --uninstall [options] <extension-id-or-alias>

Examples:
  curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- quick-markdown
  curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall quick-markdown

Options:
  --uninstall          Remove an installed extension.
  --repo OWNER/REPO    GitHub repo to read from. Default: johnlindquist/cmux-extensions
  --ref REF            Git ref to read from. Default: main
  --base-url URL       Raw base URL override.
  --config PATH        cmux config path. Default: ~/.config/cmux/cmux.json
  --scripts-dir PATH   Script install dir. Default: ~/.config/cmux/scripts
  -h, --help           Show help.
USAGE
}

REPO="${CMUX_EXTENSIONS_REPO:-johnlindquist/cmux-extensions}"
REF="${CMUX_EXTENSIONS_REF:-main}"
BASE_URL_OVERRIDE="${CMUX_EXTENSIONS_BASE_URL:-}"
CONFIG_FILE="${CMUX_CONFIG_FILE:-$HOME/.config/cmux/cmux.json}"
SCRIPTS_DIR_OVERRIDE="${CMUX_SCRIPTS_DIR:-}"
MODE="install"
EXTENSION_QUERY=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --uninstall) MODE="uninstall" ;;
        --repo)
            [ "$#" -ge 2 ] || die "--repo requires a value"
            REPO="$2"; shift ;;
        --ref)
            [ "$#" -ge 2 ] || die "--ref requires a value"
            REF="$2"; shift ;;
        --base-url)
            [ "$#" -ge 2 ] || die "--base-url requires a value"
            BASE_URL_OVERRIDE="$2"; shift ;;
        --config)
            [ "$#" -ge 2 ] || die "--config requires a value"
            CONFIG_FILE="$2"; shift ;;
        --scripts-dir)
            [ "$#" -ge 2 ] || die "--scripts-dir requires a value"
            SCRIPTS_DIR_OVERRIDE="$2"; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        -*) die "unknown option: $1" ;;
        *)
            if [ -n "$EXTENSION_QUERY" ]; then
                die "only one extension id may be supplied"
            fi
            EXTENSION_QUERY="$1" ;;
    esac
    shift
done

if [ "$#" -gt 0 ]; then
    if [ -n "$EXTENSION_QUERY" ]; then
        die "only one extension id may be supplied"
    fi
    EXTENSION_QUERY="$1"
fi

[ -n "$EXTENSION_QUERY" ] || { usage >&2; exit 2; }

if [ -n "$BASE_URL_OVERRIDE" ]; then
    BASE_URL="$BASE_URL_OVERRIDE"
else
    BASE_URL="https://raw.githubusercontent.com/$REPO/$REF"
fi

CONFIG_DIR="$(dirname "$CONFIG_FILE")"
SCRIPTS_DIR="${SCRIPTS_DIR_OVERRIDE:-$HOME/.config/cmux/scripts}"
EXTENSIONS_STATE_DIR="${CMUX_EXTENSIONS_STATE_DIR:-$CONFIG_DIR/extensions}"
BACKUP_DIR="${CMUX_CONFIG_BACKUP_DIR:-$CONFIG_DIR/backups}"

TMP_ROOT="${TMPDIR:-/tmp}"
TMP_DIR="$(mktemp -d "$TMP_ROOT/cmux-extensions.XXXXXX")"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

download() {
    local url="$1"
    local dest="$2"
    curl -fsSL "$url" -o "$dest"
}

# A registry/manifest-supplied relative path must stay inside the repo tree.
safe_rel_path() {
    local p="$1"
    [ -n "$p" ] || return 1
    case "$p" in
        /*) return 1 ;;
    esac
    case "/$p/" in
        *"/../"*) return 1 ;;
    esac
    return 0
}

need_perl_json() {
    /usr/bin/perl -e 'exit 0' >/dev/null 2>&1 \
        || die "system Perl (/usr/bin/perl) is required but unavailable"
}

resolve_extension() {
    local index_file="$TMP_DIR/index.tsv"
    local line
    download "$BASE_URL/registry/index.tsv" "$index_file" \
        || die "failed to download registry: $BASE_URL/registry/index.tsv"
    line="$(
        awk -F '\t' -v q="$EXTENSION_QUERY" '
            $0 ~ /^#/ || NF < 3 { next }
            {
                id=$1
                aliases=$4
                if (id == q) { print $0; exit }
                n=split(aliases, a, ",")
                for (i=1; i<=n; i++) {
                    if (a[i] == q) { print $0; exit }
                }
            }
        ' "$index_file"
    )"
    if [ -z "$line" ]; then
        printf 'cmux-extensions: unknown extension: %s\n\n' "$EXTENSION_QUERY" >&2
        printf 'Available extensions:\n' >&2
        awk -F '\t' '$0 !~ /^#/ && NF >= 3 { printf "  %-20s %s\n", $1, $5 }' "$index_file" >&2
        exit 1
    fi
    IFS=$'\t' read -r RESOLVED_ID EXTENSION_PATH REGISTRY_VERSION REGISTRY_ALIASES REGISTRY_DESCRIPTION <<EOF
$line
EOF
    safe_rel_path "$EXTENSION_PATH" || die "registry path for $RESOLVED_ID is unsafe: $EXTENSION_PATH"
}

parse_manifest() {
    local manifest_file="$1"
    /usr/bin/perl -MJSON::PP - "$manifest_file" <<'PERL'
use strict;
use warnings;
use JSON::PP;
my $file = shift @ARGV;
open my $fh, '<', $file or die "open manifest failed: $!";
binmode $fh;
my $json = do { local $/; <$fh> };
close $fh;
my $m = JSON::PP->new->decode($json);
sub out {
    print join("\t", map { defined($_) ? $_ : "" } @_), "\n";
}
out("manifestVersion", $m->{manifestVersion});
out("id", $m->{id});
out("name", $m->{name});
out("description", $m->{description});
out("version", $m->{version});
for my $script (@{ $m->{scripts} || [] }) {
    out(
        "script",
        $script->{source},
        $script->{destination} // $script->{source},
        $script->{mode} // "0755"
    );
}
my $config = $m->{config} || {};
if (my $actions = $config->{actions}) {
    out("actions", $actions->{fragment} // "", join(",", @{ $actions->{ids} || [] }));
}
if (my $shortcuts = $config->{shortcuts}) {
    out("shortcuts", $shortcuts->{fragment} // "", join(",", @{ $shortcuts->{bindings} || [] }));
}
for my $dep (@{ $m->{dependencies} || [] }) {
    out(
        "dep",
        ($dep->{required} ? "required" : "optional"),
        $dep->{type} // "command",
        $dep->{name} // "",
        $dep->{purpose} // ""
    );
}
if (ref($m->{postInstall}) eq "ARRAY") {
    out("postInstall", @{ $m->{postInstall} });
}
if (ref($m->{postUninstall}) eq "ARRAY") {
    out("postUninstall", @{ $m->{postUninstall} });
}
PERL
}

load_manifest_vars() {
    local manifest_tsv="$1"
    local line
    local -a fields
    MANIFEST_ID=""
    MANIFEST_NAME=""
    MANIFEST_DESCRIPTION=""
    MANIFEST_VERSION=""
    ACTIONS_FRAGMENT=""
    ACTION_IDS=""
    SHORTCUTS_FRAGMENT=""
    SHORTCUT_IDS=""
    SCRIPT_SOURCES=()
    SCRIPT_DESTS=()
    SCRIPT_MODES=()
    DEP_REQUIRED=()
    DEP_TYPES=()
    DEP_NAMES=()
    DEP_PURPOSES=()
    POST_INSTALL_ARGS=("cmux" "reload-config")
    POST_UNINSTALL_ARGS=("cmux" "reload-config")
    while IFS= read -r line || [ -n "$line" ]; do
        IFS=$'\t' read -r -a fields <<< "$line"
        case "${fields[0]:-}" in
            id) MANIFEST_ID="${fields[1]:-}" ;;
            name) MANIFEST_NAME="${fields[1]:-}" ;;
            description) MANIFEST_DESCRIPTION="${fields[1]:-}" ;;
            version) MANIFEST_VERSION="${fields[1]:-}" ;;
            script)
                SCRIPT_SOURCES+=("${fields[1]:-}")
                SCRIPT_DESTS+=("${fields[2]:-}")
                SCRIPT_MODES+=("${fields[3]:-0755}") ;;
            actions)
                ACTIONS_FRAGMENT="${fields[1]:-}"
                ACTION_IDS="${fields[2]:-}" ;;
            shortcuts)
                SHORTCUTS_FRAGMENT="${fields[1]:-}"
                SHORTCUT_IDS="${fields[2]:-}" ;;
            dep)
                DEP_REQUIRED+=("${fields[1]:-optional}")
                DEP_TYPES+=("${fields[2]:-command}")
                DEP_NAMES+=("${fields[3]:-}")
                DEP_PURPOSES+=("${fields[4]:-}") ;;
            postInstall) POST_INSTALL_ARGS=("${fields[@]:1}") ;;
            postUninstall) POST_UNINSTALL_ARGS=("${fields[@]:1}") ;;
        esac
    done < "$manifest_tsv"
    [ -n "$MANIFEST_ID" ] || die "manifest is missing id"
    [ "$MANIFEST_ID" = "$RESOLVED_ID" ] \
        || die "registry id '$RESOLVED_ID' does not match manifest id '$MANIFEST_ID'"
    [ -n "$MANIFEST_VERSION" ] || die "manifest is missing version"
}

check_dependencies() {
    local missing=0
    local i
    for ((i=0; i<${#DEP_NAMES[@]}; i++)); do
        local required="${DEP_REQUIRED[$i]}"
        local type="${DEP_TYPES[$i]}"
        local name="${DEP_NAMES[$i]}"
        local purpose="${DEP_PURPOSES[$i]}"
        [ -n "$name" ] || continue
        if [ "$type" = "command" ]; then
            if ! command -v "$name" >/dev/null 2>&1; then
                if [ "$required" = "required" ]; then
                    printf 'cmux-extensions: missing required command: %s' "$name" >&2
                    [ -z "$purpose" ] || printf ' — %s' "$purpose" >&2
                    printf '\n' >&2
                    missing=1
                else
                    printf 'cmux-extensions: optional command not found: %s' "$name" >&2
                    [ -z "$purpose" ] || printf ' — %s' "$purpose" >&2
                    printf '\n' >&2
                fi
            fi
        else
            warn "unknown dependency type '$type' for '$name'; ignoring"
        fi
    done
    [ "$missing" -eq 0 ] || exit 1
}

fetch_extension_files() {
    MANIFEST_FILE="$TMP_DIR/extension.json"
    MERGE_TOOL="$TMP_DIR/cmux-jsonc-merge.pl"
    MANIFEST_TSV="$TMP_DIR/manifest.tsv"
    ACTIONS_FRAGMENT_FILE=""
    SHORTCUTS_FRAGMENT_FILE=""
    SCRIPT_TMP_FILES=()

    download "$BASE_URL/$EXTENSION_PATH/extension.json" "$MANIFEST_FILE" \
        || die "failed to download extension manifest"
    parse_manifest "$MANIFEST_FILE" > "$MANIFEST_TSV"
    load_manifest_vars "$MANIFEST_TSV"

    download "$BASE_URL/libexec/cmux-jsonc-merge.pl" "$MERGE_TOOL" \
        || die "failed to download merge tool"
    chmod 700 "$MERGE_TOOL"

    if [ -n "$ACTIONS_FRAGMENT" ]; then
        safe_rel_path "$ACTIONS_FRAGMENT" || die "unsafe actions fragment path: $ACTIONS_FRAGMENT"
        ACTIONS_FRAGMENT_FILE="$TMP_DIR/actions.jsonc"
        download "$BASE_URL/$EXTENSION_PATH/$ACTIONS_FRAGMENT" "$ACTIONS_FRAGMENT_FILE" \
            || die "failed to download actions fragment"
    fi
    if [ -n "$SHORTCUTS_FRAGMENT" ]; then
        safe_rel_path "$SHORTCUTS_FRAGMENT" || die "unsafe shortcuts fragment path: $SHORTCUTS_FRAGMENT"
        SHORTCUTS_FRAGMENT_FILE="$TMP_DIR/shortcuts.bindings.jsonc"
        download "$BASE_URL/$EXTENSION_PATH/$SHORTCUTS_FRAGMENT" "$SHORTCUTS_FRAGMENT_FILE" \
            || die "failed to download shortcuts fragment"
    fi

    local i
    for ((i=0; i<${#SCRIPT_SOURCES[@]}; i++)); do
        local src="${SCRIPT_SOURCES[$i]}"
        local dest="${SCRIPT_DESTS[$i]}"
        safe_rel_path "$src" || die "unsafe script source path: $src"
        safe_rel_path "$dest" || die "unsafe script destination path: $dest"
        local tmp_script="$TMP_DIR/script-$i"
        download "$BASE_URL/$EXTENSION_PATH/$src" "$tmp_script" \
            || die "failed to download script: $src"
        SCRIPT_TMP_FILES+=("$tmp_script")
    done
}

make_backup() {
    mkdir -p "$CONFIG_DIR" "$BACKUP_DIR"
    if [ ! -f "$CONFIG_FILE" ]; then
        printf ''
        return 0
    fi
    local stamp backup
    stamp="$(date '+%Y%m%d%H%M%S')"
    backup="$BACKUP_DIR/cmux.json.$stamp.$MANIFEST_ID.bak"
    cp -p "$CONFIG_FILE" "$backup"
    printf '%s' "$backup"
}

rollback_config() {
    local backup="$1"
    if [ -n "$backup" ] && [ -f "$backup" ]; then
        cp -p "$backup" "$CONFIG_FILE"
        warn "rolled back config from backup: $backup"
    else
        rm -f "$CONFIG_FILE"
        warn "removed newly-created config after failure"
    fi
}

validate_config() {
    cmux config doctor --path "$CONFIG_FILE"
}

run_command_array() {
    if [ "$#" -eq 0 ]; then
        return 0
    fi
    "$@"
}

receipt_file() {
    printf '%s/%s/receipt.tsv' "$EXTENSIONS_STATE_DIR" "$MANIFEST_ID"
}

script_owned_by_receipt() {
    local rel="$1"
    local receipt
    receipt="$(receipt_file)"
    [ -f "$receipt" ] || return 1
    grep -Fqx $'script\t'"$rel" "$receipt"
}

install_scripts() {
    mkdir -p "$SCRIPTS_DIR"
    local i
    for ((i=0; i<${#SCRIPT_DESTS[@]}; i++)); do
        local dest="${SCRIPT_DESTS[$i]}"
        local mode="${SCRIPT_MODES[$i]}"
        local target="$SCRIPTS_DIR/$dest"
        local target_dir
        target_dir="$(dirname "$target")"
        mkdir -p "$target_dir"
        if [ -e "$target" ] && ! script_owned_by_receipt "$dest" \
            && ! cmp -s "$target" "${SCRIPT_TMP_FILES[$i]}"; then
            die "refusing to overwrite unowned script: $target"
        fi
        install -m "$mode" "${SCRIPT_TMP_FILES[$i]}" "$target"
    done
}

remove_scripts() {
    local i
    for ((i=0; i<${#SCRIPT_DESTS[@]}; i++)); do
        local dest="${SCRIPT_DESTS[$i]}"
        local target="$SCRIPTS_DIR/$dest"
        if [ ! -e "$target" ]; then
            continue
        fi
        if script_owned_by_receipt "$dest" || cmp -s "$target" "${SCRIPT_TMP_FILES[$i]}"; then
            rm -f "$target"
        else
            warn "leaving modified or unowned script in place: $target"
        fi
    done
}

write_receipt() {
    local dir receipt
    dir="$EXTENSIONS_STATE_DIR/$MANIFEST_ID"
    receipt="$dir/receipt.tsv"
    mkdir -p "$dir"
    {
        printf 'id\t%s\n' "$MANIFEST_ID"
        printf 'name\t%s\n' "$MANIFEST_NAME"
        printf 'version\t%s\n' "$MANIFEST_VERSION"
        printf 'installed_at\t%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
        printf 'repo\t%s\n' "$REPO"
        printf 'ref\t%s\n' "$REF"
        printf 'config\t%s\n' "$CONFIG_FILE"
        printf 'scripts_dir\t%s\n' "$SCRIPTS_DIR"
        local dest
        for dest in "${SCRIPT_DESTS[@]}"; do
            printf 'script\t%s\n' "$dest"
        done
    } > "$receipt"
}

remove_receipt() {
    rm -rf "$EXTENSIONS_STATE_DIR/$MANIFEST_ID"
}

merge_config_install() {
    local backup="$1"
    local -a args
    args=(
        --mode install
        --config "$CONFIG_FILE"
        --extension-id "$MANIFEST_ID"
    )
    if [ -n "$ACTIONS_FRAGMENT_FILE" ]; then
        args+=(--actions-fragment "$ACTIONS_FRAGMENT_FILE" --actions-ids "$ACTION_IDS")
    fi
    if [ -n "$SHORTCUTS_FRAGMENT_FILE" ]; then
        args+=(--shortcuts-fragment "$SHORTCUTS_FRAGMENT_FILE" --shortcut-ids "$SHORTCUT_IDS")
    fi
    if ! /usr/bin/perl "$MERGE_TOOL" "${args[@]}"; then
        rollback_config "$backup"
        exit 1
    fi
}

merge_config_uninstall() {
    local backup="$1"
    if [ ! -f "$CONFIG_FILE" ]; then
        return 0
    fi
    if ! /usr/bin/perl "$MERGE_TOOL" \
        --mode uninstall \
        --config "$CONFIG_FILE" \
        --extension-id "$MANIFEST_ID"; then
        rollback_config "$backup"
        exit 1
    fi
}

install_extension() {
    local backup
    backup="$(make_backup)"
    merge_config_install "$backup"
    if ! validate_config; then
        rollback_config "$backup"
        exit 1
    fi
    if ! install_scripts; then
        rollback_config "$backup"
        exit 1
    fi
    if ! run_command_array "${POST_INSTALL_ARGS[@]}"; then
        rollback_config "$backup"
        remove_scripts
        exit 1
    fi
    write_receipt
    note "installed $MANIFEST_ID $MANIFEST_VERSION"
}

uninstall_extension() {
    local backup
    backup="$(make_backup)"
    merge_config_uninstall "$backup"
    if [ -f "$CONFIG_FILE" ] && ! validate_config; then
        rollback_config "$backup"
        exit 1
    fi
    if ! run_command_array "${POST_UNINSTALL_ARGS[@]}"; then
        rollback_config "$backup"
        exit 1
    fi
    remove_scripts
    remove_receipt
    note "uninstalled $MANIFEST_ID"
}

need_perl_json
resolve_extension
fetch_extension_files
check_dependencies

case "$MODE" in
    install) install_extension ;;
    uninstall) uninstall_extension ;;
    *) die "internal error: unknown mode $MODE" ;;
esac

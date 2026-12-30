# Flatten a JSON document into "path<TAB>value" lines for the POSIX shell
# wgpu-native resolver. Handles the objects, arrays and scalar values used by
# dependencies/wgpu-native-dist.json. Strings are unescaped for the basic JSON
# escapes; array elements are addressed as path[0], path[1], ...
BEGIN {
    s = ""
    while ((getline line < ARGV[1]) > 0) {
        s = s line "\n"
    }
    close(ARGV[1])
    # Remove the positional argument so awk does not read the file again.
    ARGV[1] = ""
    i = 1
    n = length(s)
    parse_value("")
    exit 0
}

function skip_ws(   c) {
    while (i <= n) {
        c = substr(s, i, 1)
        if (c == " " || c == "\t" || c == "\r" || c == "\n") {
            i++
        } else {
            break
        }
    }
}

function parse_string(   c, out, escape) {
    # Current character is the opening quote.
    i++
    out = ""
    while (i <= n) {
        c = substr(s, i, 1)
        i++
        if (c == "\"") {
            break
        }
        if (c == "\\") {
            escape = substr(s, i, 1)
            i++
            if (escape == "\"" || escape == "\\" || escape == "/") {
                out = out escape
            } else if (escape == "b") {
                out = out "\b"
            } else if (escape == "f") {
                out = out "\f"
            } else if (escape == "n") {
                out = out "\n"
            } else if (escape == "r") {
                out = out "\r"
            } else if (escape == "t") {
                out = out "\t"
            } else if (escape == "u") {
                # The pinned manifest is ASCII; keep a stable placeholder for
                # non-ASCII code points rather than emitting invalid shell text.
                i += 4
                out = out "?"
            } else {
                out = out escape
            }
        } else {
            out = out c
        }
    }
    return out
}

function join_path(parent, key) {
    if (parent == "") {
        return key
    }
    return parent "." key
}

function parse_value(path,   c, key, idx, child) {
    skip_ws()
    if (i > n) {
        return
    }
    c = substr(s, i, 1)
    if (c == "{") {
        i++
        skip_ws()
        if (substr(s, i, 1) == "}") {
            i++
            return
        }
        while (i <= n) {
            skip_ws()
            if (substr(s, i, 1) != "\"") {
                return
            }
            key = parse_string()
            skip_ws()
            if (substr(s, i, 1) == ":") {
                i++
            }
            parse_value(join_path(path, key))
            skip_ws()
            c = substr(s, i, 1)
            if (c == ",") {
                i++
                continue
            }
            if (c == "}") {
                i++
                return
            }
            return
        }
        return
    }
    if (c == "[") {
        i++
        idx = 0
        skip_ws()
        if (substr(s, i, 1) == "]") {
            i++
            return
        }
        while (i <= n) {
            parse_value(path "[" idx "]")
            idx++
            skip_ws()
            c = substr(s, i, 1)
            if (c == ",") {
                i++
                continue
            }
            if (c == "]") {
                i++
                return
            }
            return
        }
        return
    }
    if (c == "\"") {
        print path "\t" parse_string()
        return
    }
    child = ""
    while (i <= n) {
        c = substr(s, i, 1)
        if (c == "," || c == "}" || c == "]" || c == " " || c == "\t" || c == "\r" || c == "\n") {
            break
        }
        child = child c
        i++
    }
    if (child != "null") {
        print path "\t" child
    }
}

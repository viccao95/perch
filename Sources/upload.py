"""Stream selected files to a dedicated SSH destination, independent of the editor root."""
import ctypes
import json
import os
from pathlib import Path
import shutil
import stat
import sys
import tempfile


def check(ok):
    if not ok:
        raise ValueError("invalid")


def entry(name):
    check(name and not name.startswith(".") and "/" not in name and name.isprintable())
    return name


def send(stream, destination, paths):
    def header(value):
        stream.write(json.dumps(value).encode()+b"\n")

    def write(parent, name, relative):
        mode=os.stat(name, dir_fd=parent, follow_symlinks=False).st_mode
        if not (stat.S_ISDIR(mode) or stat.S_ISREG(mode)):
            raise OSError("link or special file")
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
        try:
            meta = os.fstat(fd)
            if stat.S_ISDIR(meta.st_mode):
                header([relative, None])
                for child in sorted(os.listdir(fd)):
                    if not child.startswith("."):
                        write(fd, child, relative+"/"+entry(child))
            else:
                check(stat.S_ISREG(meta.st_mode))
                header([relative, meta.st_size])
                with os.fdopen(fd, "rb", closefd=False) as source:
                    shutil.copyfileobj(source, stream, 256*1024)
                after = os.fstat(fd)
                check((meta.st_size, meta.st_mtime_ns)==(after.st_size, after.st_mtime_ns))
        finally:
            os.close(fd)

    names=[entry(p.name) for p in paths]
    if len(set(names)) != len(names):
        raise FileExistsError("duplicate")
    header([str(destination),names])
    for path in paths:
        write(None, str(path), path.name)
    header(None)
    stream.flush()


def publish(source, target):
    # Atomic no-replace, including a competing upload after the initial check.
    lib = ctypes.CDLL(None, use_errno=True)
    if sys.platform == "darwin":
        code = lib.renamex_np(os.fsencode(source), os.fsencode(target), 4)
    else:
        code = lib.renameat2(-100, os.fsencode(source), -100, os.fsencode(target), 1)
    if code:
        raise OSError(ctypes.get_errno(), "publish")


def receive(stream):
    def header():
        return json.loads(stream.readline(1024*1024))
    raw, names = header()
    dest = Path(raw)
    check(dest.is_absolute() and dest != Path("/") and ".git" not in dest.parts
          and dest.resolve(strict=True)==dest and dest.is_dir())
    check(names and len(names)==len(set(names)))
    for name in names:
        if os.path.lexists(dest/entry(name)):
            raise FileExistsError(name)
    with tempfile.TemporaryDirectory(prefix=".perch-",dir=dest) as temp:
        stage = Path(temp)
        while True:
            record = header()
            if record is None:
                break
            rel, size = record
            parts = rel.split("/")
            check(parts[0] in names and all(entry(p) for p in parts))
            path = stage/rel
            if size is None:
                path.mkdir()
            else:
                check(isinstance(size,int) and size>=0)
                with path.open("xb") as out:
                    while size:
                        chunk=stream.read(min(size,256*1024))
                        check(chunk)
                        out.write(chunk)
                        size-=len(chunk)
        check(all((stage/name).exists() for name in names))
        for name in names:
            publish(stage/name, dest/name)


if __name__=="__main__":
    try:
        if len(sys.argv)>1 and sys.argv[1]=="send":
            destination,*paths=json.load(sys.stdin)
            send(sys.stdout.buffer, destination, [Path(p) for p in paths])
        else:
            receive(sys.stdin.buffer)
            print("OK")
    except FileExistsError:
        sys.exit(17)
    except (PermissionError, FileNotFoundError, NotADirectoryError):
        sys.exit(13)
    except (OSError, ValueError, AttributeError):
        sys.exit(1)

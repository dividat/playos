#!@python3@/bin/python

import argparse
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager

VERSION = "@version@"
TESTING_SYSTEM_TOP_LEVEL = "@testingToplevel@"
DISK = "@disk@"
OVMF = "@ovmf@"

# Tools
BINDFS_BIN = "@bindfs@/bin/bindfs"
QEMU_SYSTEM_X86_64 = "@qemu@/bin/qemu-system-x86_64"
QEMU_IMG = "@qemu@/bin/qemu-img"
SOCAT_BIN = "@socat@/bin/socat"

QEMU_OPENGL_OPTS = [
    '-device', 'virtio-vga-gl',
    '-display', 'gtk,gl=on',
]

QEMU_NO_OPENGL_OPTS = [
    '-vga', 'virtio'
]

DEFAULT_QEMU_OPTS = [
    '-enable-kvm',
    '-m','2048',
    '-smp', '4',
    '-cpu', 'max'
]

# set DISK to None if not substituted
if not os.path.isfile(DISK):
    DISK = None


@contextmanager
def system_partition(system):
    with tempfile.TemporaryDirectory(prefix="playos-system-partition-") as sp:
        try:
            os.makedirs(sp + "/nix/store")
            subprocess.run(
                [
                    BINDFS_BIN, "--no-allow-other", "/nix/store",
                    sp + "/nix/store"
                ],
                check=True)
            shutil.copy2(system + "/kernel", sp + "/kernel")
            shutil.copy2(system + "/initrd", sp + "/initrd")
            shutil.copy2(system + "/init", sp + "/init")
            yield sp
        finally:
            # TODO: Investigate where fusermount lives
            subprocess.run(["fusermount", "-u", sp + "/nix/store"])


class _QemuExited(Exception):
    pass


def _wait_for_socket(path, timeout=10.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if os.path.exists(path):
            return
        time.sleep(0.05)
    raise TimeoutError("Timed out waiting for VM console socket: {}".format(path))


def _connect_console(backdoor_path):
    print("Connected to VM console (press Ctrl+] to detach and stop the VM).")
    with subprocess.Popen([
        SOCAT_BIN,
        "STDIO,raw,echo=0,escape=0x1d",
        "UNIX:{}".format(backdoor_path),
    ]) as socat_proc:
        try:
            socat_proc.wait()
        finally:
            socat_proc.terminate()
    print("\nDetached from VM console.")


def run_vm(system, qemu_opts, kernel_arguments, enable_opengl=False):
    with system_partition(system) as sp, tempfile.TemporaryDirectory(
            prefix="playos-backdoor-") as backdoor_dir:
        kernel = sp + '/kernel'
        kernel_arguments = (' ').join(kernel_arguments + [
            'systemd.machine_id=f414cca8312548d29689ebf287fb67e0',
            'rauc.slot=a', 'console=tty0', 'console=hvc1'
        ])
        initrd = sp + '/initrd'
        virtfs_opts = 'local,path={},security_model=none,multidevs=remap,mount_tag=system,readonly=on'.format(
            sp)
        video_opts = QEMU_OPENGL_OPTS if enable_opengl else QEMU_NO_OPENGL_OPTS
        backdoor_socket = '{}/backdoor'.format(backdoor_dir)
        control_socket = '{}/not-working-shell'.format(backdoor_dir)
        print("\nsystem partition at:\n\t{}".format(sp))
        print("Kernel arguments:\n\t{}".format(kernel_arguments))
        opts = [
            '-kernel', kernel,
            '-initrd', initrd,
            '--virtfs', virtfs_opts,
            '-append', kernel_arguments,
            # Non-interactive shell used by the "backdoor" in <nixos/modules/test-instrumentation.nix>.
            '-chardev', 'socket,id=shell,path={},server=on,wait=off'.format(control_socket),
            '-device', 'virtio-serial',
            '-device', 'virtconsole,chardev=shell',
            # This is hvc1 and will show a login prompt
            '-chardev', 'socket,id=backdoor,path={},server=on,wait=off'.format(backdoor_socket),
            '-device', 'virtio-serial',
            '-device', 'virtconsole,chardev=backdoor'
        ] + video_opts + qemu_opts
        print("Starting QEMU:")
        print('\t' + ' '.join([QEMU_SYSTEM_X86_64] + opts))
        with subprocess.Popen(
            [QEMU_SYSTEM_X86_64] + opts,
            stdin=subprocess.DEVNULL,
        ) as proc:
            def on_sigchld(*args, **kwargs):
                if proc.poll() is not None:
                    signal.signal(signal.SIGCHLD, old_sigchld)
                    raise _QemuExited()

            old_sigchld = signal.signal(signal.SIGCHLD, on_sigchld)
            try:
                on_sigchld()
                answer = None
                if sys.stdin.isatty():
                    try:
                        answer = input("Attach to console? [y/n] ").strip().lower()
                    except EOFError:
                        pass

                if answer in ("y", "yes"):
                    _wait_for_socket(backdoor_socket)
                    _connect_console(backdoor_socket)
                else:
                    print("You can still access the console with:\n\tsocat STDIO,raw,echo=0,escape=0x1d UNIX:{}".format(backdoor_socket))
                    print("")
                    print("Press Ctrl+C to stop the VM and exit")
                    proc.wait()
            except _QemuExited:
                if proc.returncode != 0:
                    raise subprocess.CalledProcessError(
                        proc.returncode, proc.args
                    ) from None
            except KeyboardInterrupt:
                pass
            finally:
                signal.signal(signal.SIGCHLD, old_sigchld)
                proc.terminate()


@contextmanager
def disk_overlay(disk):
    with tempfile.TemporaryDirectory(prefix='playos-disk-overlay-') as temp:
        # Create a disk overlay
        subprocess.run(
            [
                QEMU_IMG, 'create', '-f', 'qcow2', '-b', disk, '-F', 'raw',
                temp + "/disk-overlay.qcow2"
            ],
            check=True)

        # Copy NVRAM and make writeable
        shutil.copy2(OVMF, temp + "/OVMF.fd")
        os.chmod(temp + "/OVMF.fd", stat.S_IREAD | stat.S_IWRITE)

        try:
            yield temp
        finally:
            pass


def run_disk(disk, qemu_opts=DEFAULT_QEMU_OPTS):
    with disk_overlay(disk) as overlay:
        print("disk overlay at {}".format(overlay))
        _qemu(['-pflash', overlay + '/OVMF.fd'] + qemu_opts +
              [overlay + '/disk-overlay.qcow2'])


def _qemu(opts):
    try:
        print("Starting QEMU:")
        print('\t' + ' '.join([QEMU_SYSTEM_X86_64] + opts))
        subprocess.run([QEMU_SYSTEM_X86_64] + opts, check=True)
    except KeyboardInterrupt:
        pass


def main(opts):
    if opts.disk:
        if DISK:
            run_disk(DISK, opts.qemu_options)
        else:
            print("ERROR: disk not built.")
            exit(1)
    else:
        run_vm(TESTING_SYSTEM_TOP_LEVEL, opts.qemu_options, opts.kernel_args,
               enable_opengl=opts.enable_opengl)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(
        description="Run PlayOS in a Virtual Machine.",
        epilog=
        "By default a system is started with testing instrumentation activated. This testing system does not boot via GRUB and has no disks attached. This is useful for rapidly testing higher-level system configurations. If you want to test lower-level system components use the '--disk' option which will start a system without test instrumentation."
    )
    parser.add_argument('-v', '--version', action='version', version=VERSION)
    parser.add_argument(
        '-d',
        '--disk',
        action='store_true',
        help="Use disk with full system. Requires the disk to have been built."
    )
    parser.add_argument(
        '-a',
        action='append',
        dest="kernel_args",
        default=[],
        help=
        "Additional Kernel Arguments to pass. Note that these arguments are ignored when booting from disk (as the bootloader specifies the kernel arguments)."
    )
    parser.add_argument(
        '--opengl',
        dest='enable_opengl',
        action='store_true',
        help="Enable a GPU with OpenGL support. Might require nixGL on non-NixOS systems"
    )
    parser.add_argument(
        '-q',
        dest='qemu_options',
        metavar="QEMU_OPTION",
        nargs=argparse.REMAINDER,
        default=DEFAULT_QEMU_OPTS,
        help="Pass remaining command line arguments directly to QEMU.")
    main(parser.parse_args())

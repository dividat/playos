#!@python3@/bin/python

import tempfile
from contextlib import contextmanager
import subprocess
import os
import stat
import shutil
import argparse

VERSION = "@version@"
TESTING_SYSTEM_TOP_LEVEL = "@testingToplevel@"
DISK = "@disk@"
OVMF = "@ovmf@"

# Tools
BINDFS_BIN = "@bindfs@/bin/bindfs"
QEMU_SYSTEM_X86_64 = "@qemu@/bin/qemu-system-x86_64"
QEMU_IMG = "@qemu@/bin/qemu-img"

QEMU_OPENGL_OPTS = [
    '-device', 'virtio-vga-gl,xres=1920,yres=1080',
    '-display', 'gtk,gl=on',
]

QEMU_NO_OPENGL_OPTS = [
    '-device', 'virtio-vga,xres=1920,yres=1080',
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


def run_vm(system, qemu_opts, kernel_arguments, enable_opengl=False, attach=False):
    with system_partition(system) as sp, tempfile.TemporaryDirectory(
            prefix="playos-backdoor-") as backdoor_dir:
        kernel = sp + '/kernel'
        kernel_arguments = (' ').join([
            'systemd.machine_id=f414cca8312548d29689ebf287fb67e0',
            'rauc.slot=a', 'console=tty0', 'console=hvc1',
            'quiet', 'splash', 'plymouth.ignore-serial-consoles',
            'loglevel=3', 'systemd.show_status=auto',
        ] + kernel_arguments)
        initrd = sp + '/initrd'
        virtfs_opts = 'local,path={},security_model=none,multidevs=remap,mount_tag=system,readonly=on'.format(
            sp)
        video_opts = QEMU_OPENGL_OPTS if enable_opengl else QEMU_NO_OPENGL_OPTS
        print("\nsystem partition at:\n\t{}".format(sp))
        print("Kernel arguments:\n\t{}".format(kernel_arguments))
        if attach:
            backdoor_opts = [
                '-chardev', 'stdio,id=backdoor,mux=on,signal=off',
                '-mon', 'chardev=backdoor',
            ]
            print("Console attached (Ctrl+a h for help, Ctrl+a x to exit).")
        else:
            backdoor_opts = [
                '-chardev', 'socket,id=backdoor,path={}/backdoor,server=on,wait=off'.format(backdoor_dir),
            ]
            print("Backdoor activated. Access console with following command:\n\tsocat STDIO,raw,echo=0,escape=0x03 UNIX:{}/backdoor".format(backdoor_dir))
        _qemu([
            '-kernel', kernel,
            '-initrd', initrd,
            '--virtfs', virtfs_opts,
            '-append', kernel_arguments,
            # Unused shell. This is used by the "backdoor" in <nixos/modules/test-instrumentation.nix>.
            '-chardev', 'socket,id=shell,path={}/not-working-shell,server=on,wait=off'.format(backdoor_dir),
            '-device', 'virtio-serial',
            '-device', 'virtconsole,chardev=shell',
            # This is hvc1 and will show a login prompt
        ] + backdoor_opts + [
            '-device', 'virtio-serial',
            '-device', 'virtconsole,chardev=backdoor'
        ] + video_opts + qemu_opts)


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
               enable_opengl=opts.enable_opengl, attach=opts.attach)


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
        '--attach',
        action='store_true',
        help="Attach the VM console and QEMU monitor directly to stdio. Ctrl+a is used as the QEMU escape/control key."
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

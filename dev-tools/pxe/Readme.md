# PXE Boot Server for PlayOS

A Nix flake that runs a local PXE boot server (`dnsmasq` + iPXE + HTTP) for
booting PlayOS images. Useful for local dev/testing, since it allows to test
on real hardware without having to re-flash USBs.

## Quick start

### 1. Build a netboot image

To build PlayOS live netboot, in the repo root run:

    NIXPKGS_ALLOW_UNFREE=1 QUICK_BUILD=1 nix-build -A components.live.netboot

To build the PlayOS installer netboot (do not use `QUICK_BUILD=1`, as weaker
compression causes the squashfs image to exceed the 4 GiB CPIO limit):

    NIXPKGS_ALLOW_UNFREE=1 nix-build -A components.installer.netboot

Note: netbooting the installer will not work on machines with less than 8 GB of
RAM, as UEFI cannot load the massive 3 GiB `initrd` (`EFI_OUT_OF_RESOURCES`).


### 2. Start the PXE server

#### Option A: Direct Ethernet cable (standalone DHCP)

Connect your workstation and the target PlayOS machine directy via an Ethernet
cable.

Assuming your Ethernet interface is `eth0`, run (from the repo root):

    nix run ./dev-tools/pxe -- \
      -i eth0 \
      --mode dhcp \
      --ufw \
      ./result

(Note: `./result` is a folder holding the netboot image from the previous step.)

Note: root privileges are required to bind to privileged ports for dnsmasq and
controlling the firewall (when `--ufw` is passed).

#### Option B: Existing LAN (ProxyDHCP)

If both machines are on an existing network that already has a DHCP server,
you can use `proxy` mode, so the existing DHCP server continues assigning
IPs while `dnsmasq` only replies with PXE boot options:

    nix run ./dev-tools/pxe -- \
      -i eth0 \
      --mode proxy \
      --ufw \
      ./result


Note: not all target devices might support this and the LAN router might drop
the ProxyDHCP responses, so this is a bit less reliable.


### 3. Boot the target machine

1. Ensure **Secure Boot** is disabled in the target machine's UEFI/BIOS.
2. Enable **Network / PXE Boot** in UEFI/BIOS and select the network
   interface from the boot menu.

## Firewall

If your host runs `ufw`, pass `--ufw` to temporarily open the required ports on
the selected interface (they are removed automatically when `run-pxe` exits).

For other firewalls, allow the following ports on the selected interface:

- `67/udp` (DHCP)
- `69/udp` (TFTP)
- `4011/udp` (ProxyDHCP, when using `--mode proxy`)
- `8080/tcp` (HTTP, or whatever you pass to `--http-port`)

## Troubleshooting

- **UEFI NIC hangs after loading iPXE**: try `--snp` to use `snp.efi` (UEFI's
  built-in network driver) instead of `ipxe.efi`.

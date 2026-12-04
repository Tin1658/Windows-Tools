# AutoClone v0.1 — prototype, not production validated

Full-disk Windows 10/11 x64 deployment using Microsoft DISM FFU and WinPE. No paid cloning software, no uploaded images, no automatic disk selection. This is an isolated subproject; existing Windows-Tools scripts are untouched.

## First-time build (technician PC)
1. Download this repository as ZIP and extract to a local writable folder.
2. Install the matching official Windows ADK (Deployment Tools) and WinPE add-on: https://learn.microsoft.com/windows-hardware/get-started/adk-install
3. Open **Deployment and Imaging Tools Environment** as Administrator. Change to this AutoClone directory and execute:
   `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build.ps1`
4. Use Rufus (https://rufus.ie/) to write AutoClone-WinPE.iso to a spare USB. **Rufus erases that USB**. Do not use the image-storage drive. If Start.cmd/Start.ps1 are not visible after writing, copy both to the USB root yourself. Firmware/Secure Boot compatibility varies; use supported signed boot media. Do not disable protections casually.
5. Connect separate NTFS USB HDD/SSD with sufficient free space. The FFU and JSON manifest are stored in AutoCloneImages. Boot USB can be small; FFU size is data dependent.

## Capture a dedicated reference PC
Back up first. Use only an authorized, dedicated master. Remove personal/customer data, keys, tokens and accounts; verify Windows/app licensing. Use GPT/UEFI, basic non-encrypted disk, no VSS-enabled disk. Disable VSS only under approved maintenance procedures; this script does not change it. Decryption must be completed, not merely suspended. Verify no other data disk is selected.
Run Start.cmd > 1, confirm PREPARE. Sysprep shuts down; use the firmware boot menu to boot WinPE, not Windows. WinPE menu > 1, choose external NTFS storage letter and source disk number, image name, attest and confirm. DISM captures every partition of the selected disk. SHA-256 is computed before the completed image and manifest become eligible to deploy. Failed partial files remain for manual review, never accepted as complete.

## Deploy
On destination PC run Start.cmd > 2 to restart into Windows Advanced Startup; choose Use a device > USB (if available), otherwise the firmware boot menu. A single universal automatic USB boot cannot be guaranteed. If Windows cannot start, use the firmware boot menu directly.
WinPE > 2: choose NTFS USB storage, image name, verify SHA-256 and DISM metadata, select destination by number/model/serial/size, then confirm ERASE AND DEPLOY and DISK number. ALL destination partitions/data may be overwritten. Disconnect unnecessary disks first. No auto-clean or auto-retry. If DISM refuses an existing layout, stop; inspect and use an approved disk preparation procedure.
Target disk must be at least the original disk capacity (bytes) and same logical sector size. v0.1 intentionally does not optimize/shrink images. Remove USB media, confirm REBOOT. Complete Windows OOBE. Run Start.cmd > 3 to assign a unique name (e.g. PC-002), restart. Menu 4 shows IP and printers; configure unique IP via DHCP or administrator-assigned static IP; verify print ports and test page. Sysprep generalizes Windows identity but does not guarantee third-party agent identifiers, credentials, printers or activation will carry over unchanged. Hardware serial numbers should not be modified.

## Safety and limitations
- No live disk capture, USB target writes, image uploads or hidden firmware modifications.
- USB data store only; network image storage not implemented. The complete selected physical disk is captured, not other disks.
- Source VSS / full-disk encryption / generalization are operator-attested in WinPE; no independent proof. The launcher checks mounted source volumes' BitLocker status.
- SHA-256 detects corruption, not malicious substitution of both image and manifest. Keep both on trusted media.
- GPT/UEFI x64 Windows 10/11; ARM, MBR, smaller disks, domain join, VMD/RAID driver injection and automated printer provisioning not supported/tested. Drivers and activation may need attention.
- ISO is built on Windows with official ADK; not distributed in Git. No Windows/WinPE or physical-disk execution has been verified here. Test only in disposable UEFI VM with sacrificial disks first: capture, wrong hash rejection, too-small disk rejection, cancellation, successful deploy, OOBE, rename, network/printer checks. Do not deploy to customer PCs before validation.

Sources: https://learn.microsoft.com/windows-hardware/manufacture/desktop/deploy-windows-using-full-flash-update--ffu
https://learn.microsoft.com/windows-hardware/manufacture/desktop/winpe-adding-powershell-support-to-windows-pe
https://learn.microsoft.com/windows-hardware/manufacture/desktop/sysprep--generalize--a-windows-installation

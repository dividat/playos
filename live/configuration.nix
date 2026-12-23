# Extra configuration for the live PlayOS image
{ lib, playosModule }:
with lib;
{
  imports = [
    playosModule
  ];

  config = {
    # Set up as completely volatile system
    fileSystems."/boot" = {
      device = "tmpfs";
      fsType = "tmpfs";
      options = [ "mode=0755" ];
    };
    playos.storage = {
      systemPartition.enable = false;
      persistentDataPartition = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [ "mode=0755" ];
      };
    };

    # Live system does not self update or need monitoring
    playos.selfUpdate.enable = false;
    playos.monitoring.enable = mkForce false;

    # There is no persistent state for a live system
    system.stateVersion = lib.trivial.release;
  };
}

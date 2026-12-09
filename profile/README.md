# ShipSoft 

Organisation to manage and develop all software used by the SHiP experiment.

The [SHiP software documentation](https://shipsoft.github.io/Documentation/) covers installing, running and developing the software. If you are new to SHiP, start with the [onboarding page](https://shipsoft.github.io/Documentation/first-steps/).

[FairShip](https://github.com/ShipSoft/FairShip) is the main offline software framework, which is used for full simulation, reconstruction and analysis.

The software is built with [pixi](https://pixi.sh) against conda packages, most of them from conda-forge and the rest built from the recipes in [ship-conda-recipes](https://github.com/ShipSoft/ship-conda-recipes) and published to the [ship-experiment/stable channel](https://prefix.dev/channels/@ship-experiment/stable).

Legacy CVMFS releases are built with [aliBuild](https://github.com/alisw/alibuild) from the recipes in [shipdist](https://github.com/ShipSoft/shipdist), and tracked in [cvmfs_release](https://github.com/ShipSoft/cvmfs_release).

## Organisation

Meeting can be found in the [SHiP Software](https://indico.cern.ch/category/9389/) Indico category, there is a weekly meeting every Monday 11:00 CERN time.

For general discussion, please make sure that you are subscribed to the [ship-software](https://e-groups.cern.ch/e-groups/Egroup.do?egroupId=10124506) e-group. A [Mattermost](https://mattermost.web.cern.ch/ship/channels/software) channel is also available.

Please report issues in the issue trackers of the relevant repositories.

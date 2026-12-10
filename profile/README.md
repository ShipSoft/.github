# ShipSoft

Software for the [SHiP experiment](https://ship.web.cern.ch/).

## Getting started

The [SHiP software documentation](https://shipsoft.github.io/Documentation/) covers
installation, running and development for each package. If you are new to SHiP or
CERN, start with the [onboarding page](https://shipsoft.github.io/Documentation/first-steps/).
The [tutorials](https://github.com/ShipSoft/tutorials) repository has the tutorial
booklet, which goes from git and pixi to running the simulation and digitisation and
analysing the output.

## Amaru

Amaru is the SHiP software framework, and all new development goes into it. Its main
components are:

| Component | Repositories |
| --- | --- |
| Simulation | [aegir](https://github.com/ShipSoft/aegir) (based on Phlex), with the GENIE neutrino plugin [aegir-genie](https://github.com/ShipSoft/aegir-genie) |
| Digitisation | [Shannon](https://github.com/ShipSoft/Shannon) |
| Reconstruction | [Trout](https://github.com/ShipSoft/Trout) |
| Event display | [sea-cucumber](https://github.com/ShipSoft/sea-cucumber) |
| Detector geometry | [Geometry](https://github.com/ShipSoft/Geometry) (GeoModel description) and [geometry_service](https://github.com/ShipSoft/geometry_service) (access library) |
| Magnetic field | [field_service](https://github.com/ShipSoft/field_service) and the [field_maps](https://github.com/ShipSoft/field_maps) |
| Event data model | [data-model](https://github.com/ShipSoft/data-model) |
| Random numbers | [ship-random](https://github.com/ShipSoft/ship-random) |
| Integration tests | [integration-tests](https://github.com/ShipSoft/integration-tests), which run the whole chain |

Milestones and tasks are tracked in [planning](https://github.com/ShipSoft/planning)
and in the *Amaru* organisation project.

## Building and packaging

The software is built with [pixi](https://pixi.sh) against conda packages. Most come
from conda-forge; the rest are built from the recipes in
[ship-conda-recipes](https://github.com/ShipSoft/ship-conda-recipes) and published to
the [ship-experiment/stable](https://prefix.dev/channels/@ship-experiment/stable)
channel. The [developer guide](https://shipsoft.github.io/Documentation/dev-guide/)
and the [packaging guide](https://shipsoft.github.io/Documentation/packaging/) have
the details.

## Legacy software

> [!WARNING]
> FairShip and the CVMFS releases are kept running for existing studies, but they are
> being phased out. Use Amaru for new work.

- [FairShip](https://github.com/ShipSoft/FairShip) is the FairRoot-based framework
  that Amaru replaces. See the
  [FairShip documentation](https://shipsoft.github.io/Documentation/fairship/).
- The CVMFS releases (`source /cvmfs/ship.cern.ch/<release>/setUp.sh`) are built with
  [aliBuild](https://github.com/alisw/alibuild) from the recipes in
  [shipdist](https://github.com/ShipSoft/shipdist). Release notes up to 25.11 are in
  the archived [cvmfs_release](https://github.com/ShipSoft/cvmfs_release) repository,
  and later ones in the
  [shipdist changelog](https://github.com/ShipSoft/shipdist/blob/main/CHANGELOG.md).

## Getting in touch

The software meeting is every Monday at 11:00 CERN time. Agendas are in the
[SHiP Software](https://indico.cern.ch/category/9389/) Indico category.

For general discussion, subscribe to the
[ship-software](https://e-groups.cern.ch/e-groups/Egroup.do?egroupId=10124506)
e-group or join the [Mattermost channel](https://mattermost.web.cern.ch/ship/channels/software).

Please report issues in the issue tracker of the relevant repository.

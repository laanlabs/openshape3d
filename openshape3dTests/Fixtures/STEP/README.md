# STEP fixtures

`assembly-names-colours.step` is an AP214 assembly written through OCCT's
XDE document (the library the app links), with a one-off helper that is not
part of the app:

- product `Fixture`, the assembly;
- product `Plate`, a 60 x 20 x 5 mm box, colour 0.2 / 0.4 / 0.8, placed once;
- product `Pin`, a cylinder of radius 2 and height 12, colour 0.9 / 0.6 / 0.1,
  placed twice, 30 mm apart.

`STEPKitTests.testAnAssemblysPartsKeepTheirNamesAndColours` reads it.

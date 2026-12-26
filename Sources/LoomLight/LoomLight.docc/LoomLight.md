# ``LoomLight``

The light an interface is seen in, the sky, and what pigments do to light.

## Overview

``Lighting`` is what falls on an interface: ``Lighting/light``, ``Lighting/dark``, or that of a sky.

``Daylight`` is the light at a place and a time: the colours of the sky, the light that lies on things, and where it comes from.

```swift
let light = Daylight(at: secondsSince1970, from: Place(latitude: 52.5, longitude: 13.4))
```

Light has eight bands of wavelength here instead of three colours. That is enough for blue and yellow glass to make green.

## Topics

- ``Appearance``
- ``Lighting``
- ``Place``
- ``Sun``
- ``Daylight``
- ``Spectrum``

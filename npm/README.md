# <img src="https://raw.githubusercontent.com/roman-mkh/puregrain/master/logo/c64/lockup.svg" width="540" alt="puregrain">

Dithering for PNG images on the command line: error diffusion with 13
kernels (Floyd–Steinberg, Atkinson, Jarvis–Judice–Ninke, Ostromoukhov,
Zhou–Fang and more), ordered (Bayer) dithering, retro palettes, a choice
of gamma, and the screens of the ZX Spectrum, the Commodore 64 and the
MSX1, written as the machines' own files.

It gives the same pixels as [puregrain lab](https://roman-mkh.github.io/puregrain/),
the same dithering in the browser, and the machines' files byte for byte.

![A scarlet macaw's head three times: the original photo, dithered to 16 colors, and to black and white; under each, a circle magnifies the eye seven times, where the single pixels show](https://raw.githubusercontent.com/roman-mkh/puregrain/master/pictures/showcase.png)

The macaw from puregrain's [sample picture](https://github.com/roman-mkh/puregrain/blob/master/pictures/README.md):
as it is, dithered to the PC's 16 colors (CGA), and to black and white,
both with Floyd–Steinberg. The circles magnify the eye seven times.
*If the page is narrower than the picture, your browser shrinks it, and
the dots blur into patterns: click the picture to see it at full size.*

## Run it

Needs Node.js 22 or later. Without installing anything, these two
commands make the pictures above:

```bash
npx puregrain macaw-and-toucan.png colors.png --palette cga16
npx puregrain macaw-and-toucan.png bw.png --palette bw
```

Save [the picture](https://raw.githubusercontent.com/roman-mkh/puregrain/master/pictures/macaw-and-toucan.png) first, or download it with
`curl -LO https://raw.githubusercontent.com/roman-mkh/puregrain/master/pictures/macaw-and-toucan.png`
(in Windows PowerShell, `curl.exe`).

Or install the `puregrain` command, and leave out `npx`:

```bash
npm install --global puregrain
puregrain photo.png out.png --palette c64 --kernel atkinson
```

## Examples

```bash
# 1-bit black and white, with Floyd–Steinberg (a color picture is turned gray first)
puregrain photo.png bw.png

# 4 levels per color channel, with Atkinson
puregrain photo.png levels.png --levels 4 --kernel atkinson

# ordered dithering with the 4×4 Bayer map
puregrain photo.png bayer.png --bayer 4

# a ZX Spectrum screen, as the Spectrum's own screen file (from a 256×192 picture)
puregrain screen.png screen.scr --machine zx-spectrum --bayer 2

# a Commodore 64 program that shows the picture (from a 320×200 picture)
puregrain screen.png screen.prg --machine c64-hires --bayer 2
```

View the results at 100% zoom: any other zoom blurs the dots or adds
patterns that aren't in the file. `puregrain --help` lists the options;
what each does, with more examples:
[the command-line tool's documentation](https://github.com/roman-mkh/puregrain/blob/master/cli/README.md).

## More

- [puregrain lab](https://roman-mkh.github.io/puregrain/): a web app for
  dithering in the browser, with nothing to install. Try the settings
  there; here they give the same pixels.
- [The library](https://pursuit.purescript.org/packages/purescript-puregrain),
  for dithering inside PureScript programs.
- [Source, docs and issues](https://github.com/roman-mkh/puregrain).

## License

[MIT](https://github.com/roman-mkh/puregrain/blob/master/LICENSE). The logo
has [terms of its own](https://github.com/roman-mkh/puregrain/blob/master/logo/LICENSE.md).
The command's bundle also contains code compiled from open-source
PureScript packages; their licenses are in the package's
`THIRD-PARTY-NOTICES.txt`.

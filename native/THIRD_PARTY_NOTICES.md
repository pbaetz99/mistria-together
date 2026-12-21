# Third-party notices

Mistria Together's native code is GPL-3.0 (see `/LICENSE`). Parts of it come from or follow other open-source work:

| Where | Origin | License |
|---|---|---|
| `third_party/bearssl/` | BearSSL 0.6, Thomas Pornin | MIT (`third_party/bearssl/LICENSE.txt`) |
| `third_party/monocypher/` | Monocypher 4.0.2, Loup Vaillant and contributors | BSD-2-Clause or CC0 (`third_party/monocypher/LICENCE.md`) |
| `net/artbuild.c` (inflate) | adapted from `puff.c` in zlib, Mark Adler | zlib license, below |
| `net/lnl_chan.c` | follows the reliable channel of LiteNetLib 2.0.0 (`ReliableChannel.cs`), Ruslan Pyrch | MIT, below |

## zlib license (puff.c)

Copyright (C) 2002-2013 Mark Adler, all rights reserved. Modified for Mistria Together (single-call inflate with a bounded output).

This software is provided 'as-is', without any express or implied warranty. In no event will the author be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial applications, and to alter it and redistribute it freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not claim that you wrote the original software. If you use this software in a product, an acknowledgment in the product documentation would be appreciated but is not required.
2. Altered source versions must be plainly marked as such, and must not be misrepresented as being the original software.
3. This notice may not be removed or altered from any source distribution.

## MIT license (LiteNetLib)

Copyright (c) 2020 Ruslan Pyrch

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

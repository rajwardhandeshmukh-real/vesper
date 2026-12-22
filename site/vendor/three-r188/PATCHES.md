# Changes to three.js r188 here

So the site runs in browsers older than import maps and class static blocks (iOS 15 to 16.3):

- `examples/jsm/**`: `from 'three'` is `from '../../../build/three.module.js'`.
- `build/three.core.js`: the six `static { this.prototype.isX = true; }` blocks are static fields.

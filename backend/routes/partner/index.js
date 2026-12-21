const express = require('express');
const { requireAuth } = require('../../middleware/auth');

const router = express.Router();
router.use(requireAuth);
router.use(require('./orgs').router);
router.use(require('./outlets').router);
router.use(require('./operations').router);
router.use(require('./tariffs').router);
router.use(require('./money').router);
router.use(require('./insight').router);

module.exports = router;

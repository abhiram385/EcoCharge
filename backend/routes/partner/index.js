const express = require('express');
const { requireAuth } = require('../../middleware/auth');

const router = express.Router();
router.use(requireAuth);
router.use(require('./orgs').router);
router.use(require('./outlets').router);

module.exports = router;

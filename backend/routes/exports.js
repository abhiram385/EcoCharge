// The download link for a big export. The token in the link is the credential,
// and the person who asked must still be allowed to see the data.
const express = require('express');
const { pool } = require('../db/pool');
const { asyncHandler } = require('../middleware/asyncHandler');
const { check } = require('../auth/permissions');
const { EXPORTS, sendCsv, sha256 } = require('../services/exports');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();

// GET /api/exports/:id?token=
router.get('/:id', asyncHandler(async (req, res) => {
  const job = isUuid(req.params.id)
    ? (await pool.query(
        'SELECT * FROM export_jobs WHERE id = $1 AND token_hash = $2 AND expires_at > now()',
        [req.params.id, sha256(String(req.query.token || ''))]
      )).rows[0]
    : null;
  if (!job) throw new HttpError(404, 'This link has expired or is not valid');
  const spec = EXPORTS[job.kind];
  await check(pool, { id: job.requested_by }, spec.permission, { type: 'org', id: job.org_id });
  if (job.status !== 'ready') {
    return res.status(202).json({ status: 'pending', message: 'Still being prepared. Try again in a minute.' });
  }
  sendCsv(res, spec.filename(job.params), job.content);
}));

module.exports = router;

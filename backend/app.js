require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const morgan = require('morgan');

const authRoutes = require('./routes/auth');
const stationRoutes = require('./routes/stations');
const vehicleRoutes = require('./routes/vehicles');
const bookingRoutes = require('./routes/bookings');
const sessionRoutes = require('./routes/sessions');
const walletRoutes = require('./routes/wallet');
const swapRoutes = require('./routes/swap');
const dashboardRoutes = require('./routes/dashboard');
const trackerRoutes = require('./routes/tracker');
const historyRoutes = require('./routes/history');
const partnerRoutes = require('./routes/partner');
const adminRoutes = require('./routes/admin');
const notificationRoutes = require('./routes/notifications');
const webhookRoutes = require('./routes/webhooks');
const exportRoutes = require('./routes/exports');
const reviewRoutes = require('./routes/reviews');
const incidentRoutes = require('./routes/incidents');
const careRoutes = require('./routes/care');

const app = express();

// Behind a reverse proxy the caller's address comes from it, or every user
// would share one per-IP limit. Render is one such proxy.
const proxyHops = process.env.TRUST_PROXY || (process.env.RENDER ? 1 : 0);
if (proxyHops) app.set('trust proxy', Number(proxyHops));

app.use(helmet());
app.use(cors());
// Keep the raw body around so webhook signatures can be verified byte-for-byte
// (see routes/tracker.js — the SMS Gateway HMAC-signs its webhook payloads).
app.use(express.json({ verify: (req, _res, buf) => { req.rawBody = buf; } }));
app.use((req, _res, next) => {
  if (!req.body) req.body = {};
  next();
});
if (process.env.NODE_ENV !== 'test') {
  // Export links carry their token in the address, so they aren't logged.
  app.use(morgan(process.env.NODE_ENV === 'production' ? 'combined' : 'dev', {
    skip: (req) => req.originalUrl.startsWith('/api/exports/'),
  }));
}

app.get('/health', (req, res) => res.json({
  status: 'ok',
  service: 'ecocharge-backend',
  environment: process.env.APP_ENV,
}));

app.use('/api/auth', authRoutes);
app.use('/api/stations', stationRoutes);
app.use('/api/vehicles', vehicleRoutes);
app.use('/api/bookings', bookingRoutes);
app.use('/api/sessions', sessionRoutes);
app.use('/api/wallet', walletRoutes);
app.use('/api/swap', swapRoutes);
app.use('/api/dashboard', dashboardRoutes);
app.use('/api/tracker', trackerRoutes);
app.use('/api/history', historyRoutes);
app.use('/api/partner', partnerRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api/notifications', notificationRoutes);
app.use('/api/webhooks', webhookRoutes);
app.use('/api/exports', exportRoutes);
app.use('/api/reviews', reviewRoutes);
app.use('/api/incidents', incidentRoutes);
app.use('/api/care', careRoutes);

// Centralized error handler
app.use((err, req, res, next) => {
  if (err.status && err.status < 500) {
    return res.status(err.status).json({ error: err.message, ...err.extra });
  }
  // A malformed id or timestamp is the caller's mistake, not ours.
  if (['22P02', '22007', '22008'].includes(err.code)) {
    return res.status(400).json({ error: 'That request has an invalid value' });
  }
  console.error(err);
  res.status(err.status || 500).json({ error: err.status ? err.message : 'Something went wrong. Please try again.' });
});

app.use((req, res) => res.status(404).json({ error: 'Not found' }));

module.exports = app;

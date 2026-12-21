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

const app = express();

// Behind our own reverse proxy (AWS), take the caller's address from it, or
// every user would share one rate limit. Unset elsewhere.
if (process.env.TRUST_PROXY) app.set('trust proxy', Number(process.env.TRUST_PROXY));

app.use(helmet());
app.use(cors());
// Keep the raw body around so webhook signatures can be verified byte-for-byte
// (see routes/tracker.js — the SMS Gateway HMAC-signs its webhook payloads).
app.use(express.json({ verify: (req, _res, buf) => { req.rawBody = buf; } }));
app.use(morgan(process.env.NODE_ENV === 'production' ? 'combined' : 'dev'));

app.get('/health', (req, res) => res.json({ status: 'ok', service: 'ecocharge-backend' }));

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

// Centralized error handler
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'Something went wrong. Please try again.' });
});

app.use((req, res) => res.status(404).json({ error: 'Not found' }));

const PORT = process.env.PORT || 4000;
app.listen(PORT, () => {
  console.log(`EcoCharge backend running on port ${PORT}`);
});

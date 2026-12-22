-- People who may open the manufacturer console. Separate from EcoCharge staff.
CREATE TABLE manufacturers (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Which sign-in a notification belongs to, so business alerts never show in the customer app.
ALTER TABLE notifications ADD COLUMN audience TEXT NOT NULL DEFAULT 'customer'
  CHECK (audience IN ('customer', 'retailer'));

// What a partner may see of a rider: first name, last 4 digits of the phone,
// and the vehicle's model and plate. Nothing else leaves this function.
// Expects rider_name, rider_phone, vehicle_make, vehicle_model, vehicle_plate.
function riderView(row) {
  return {
    firstName: (row.rider_name || '').trim().split(/\s+/)[0] || 'Rider',
    phoneLast4: row.rider_phone ? row.rider_phone.slice(-4) : null,
    vehicle: row.vehicle_model
      ? { model: `${row.vehicle_make} ${row.vehicle_model}`, plate: row.vehicle_plate }
      : null,
  };
}

const RIDER_COLUMNS = `u.name AS rider_name, u.phone AS rider_phone,
  v.make AS vehicle_make, v.model AS vehicle_model, v.reg_number AS vehicle_plate`;

module.exports = { riderView, RIDER_COLUMNS };

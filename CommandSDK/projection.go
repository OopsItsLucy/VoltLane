package main

// Keep presence information for optional values (missing != false != zero).
// Only this explicit list reaches Swift; omit routes, locations, home, work,
// keys, vehicle identifiers and account information even if present on wire.
import (
	"encoding/json"
	car "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/carserver"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/reflect/protoreflect"
	"google.golang.org/protobuf/types/known/timestamppb"
	"strings"
)

func tag(m proto.Message) string {
	msg := m.ProtoReflect()
	if !msg.IsValid() {
		return ""
	}
	var field string
	msg.Range(func(d protoreflect.FieldDescriptor, _ protoreflect.Value) bool {
		if d.ContainingOneof() != nil {
			field = string(d.Name())
		}
		return false
	})
	return field
}
func timestamp(t *timestamppb.Timestamp) int64 {
	if t == nil || t.Seconds <= 0 {
		return 0
	}
	if t.Seconds > 100000000000 && t.Seconds < 4200000000000 {
		return t.Seconds
	}
	if !t.IsValid() || t.Seconds > 4200000000 {
		return 0
	}
	return t.AsTime().UnixMilli()
}
func missingMeasurementTime(k readKind, v *car.VehicleData) bool {
	switch k {
	case readDrive:
		return v.GetDriveState() != nil && timestamp(v.GetDriveState().GetTimestamp()) == 0
	case readClimate:
		return v.GetClimateState() != nil && timestamp(v.GetClimateState().GetTimestamp()) == 0
	case readCharge:
		return v.GetChargeState() != nil && timestamp(v.GetChargeState().GetTimestamp()) == 0
	case readDoors:
		return v.GetClosuresState() != nil && timestamp(v.GetClosuresState().GetTimestamp()) == 0
	case readTires:
		return v.GetTirePressureState() != nil && timestamp(v.GetTirePressureState().GetTimestamp()) == 0
	case readMedia:
		return v.GetMediaState() != nil && timestamp(v.GetMediaState().GetTimestamp()) == 0
	case readSoftware:
		return v.GetSoftwareUpdateState() != nil && timestamp(v.GetSoftwareUpdateState().GetTimestamp()) == 0
	}
	return false
}
func project(k readKind, v *car.VehicleData) []byte {
	row := map[string]any{}
	var section string
	var stamp int64
	load := func(m proto.Message, t *timestamppb.Timestamp, name string, fields string) {
		section = name
		stamp = timestamp(t)
		msg := m.ProtoReflect()
		if !msg.IsValid() {
			return
		}
		for _, pair := range strings.Fields(fields) {
			a, b, rename := strings.Cut(pair, ":")
			if !rename {
				b = a
			}
			d := msg.Descriptor().Fields().ByName(protoreflect.Name(a))
			if d == nil || !msg.Has(d) || d.Message() != nil {
				continue
			}
			row[b] = msg.Get(d).Interface()
		}
	}
	switch k {
	case readDrive:
		data := v.GetDriveState()
		load(data, data.GetTimestamp(), "drive_state", "speed speed_float:speed")
		switch gear := tag(data.GetShiftState()); gear {
		case "P", "D", "R", "N":
			row["shift_state"] = gear
		}
		if data.GetOptionalOdometerInHundredthsOfAMile() != nil && data.GetOdometerInHundredthsOfAMile() >= 0 {
			row["odometer"] = float64(data.GetOdometerInHundredthsOfAMile()) / 100
		}
	case readClimate:
		data := v.GetClimateState()
		load(data, data.GetTimestamp(), "climate_state", "inside_temp_celsius:inside_temp outside_temp_celsius:outside_temp driver_temp_setting passenger_temp_setting is_climate_on min_avail_temp_celsius:min_avail_temp max_avail_temp_celsius:max_avail_temp is_preconditioning seat_heater_left seat_heater_right seat_heater_rear_left seat_heater_rear_center seat_heater_rear_right steering_wheel_heater steering_wheel_heat_level auto_seat_climate_left auto_seat_climate_right")
		switch mode := tag(data.GetClimateKeeperMode()); mode {
		case "Off", "On", "Dog":
			row["climate_keeper_mode"] = strings.ToLower(mode)
		case "Party", "Camp":
			row["climate_keeper_mode"] = "camp"
		}
		switch mode := tag(data.GetDefrostMode()); mode {
		case "Off", "Normal", "Max":
			row["defrost_mode"] = mode != "Off"
		}
		if data.GetOptionalCabinOverheatProtection() != nil && (data.GetOptionalAllowCabinOverheatProtection() == nil || data.GetAllowCabinOverheatProtection()) {
			switch data.GetCabinOverheatProtection() {
			case car.ClimateState_CabinOverheatProtectionOff:
				row["cabin_overheat_protection"] = "off"
			case car.ClimateState_CabinOverheatProtectionOn:
				row["cabin_overheat_protection"] = "on"
			case car.ClimateState_CabinOverheatProtectionFanOnly:
				row["cabin_overheat_protection"] = "fan"
			}
			row["supports_fan_only_cabin_overheat_protection"] = data.GetSupportsFanOnlyCabinOverheatProtection()
		}
	case readCharge:
		data := v.GetChargeState()
		load(data, data.GetTimestamp(), "charge_state", "battery_level battery_range charge_limit_soc charge_limit_soc_min charge_limit_soc_max charge_energy_added charger_voltage charger_actual_current charger_power minutes_to_full_charge charge_rate_mph:charge_rate charge_rate_mph_float:charge_rate charge_port_door_open charge_current_request charge_current_request_max")
		switch state := tag(data.GetChargingState()); state {
		case "Disconnected", "NoPower", "Starting", "Charging", "Complete", "Stopped":
			row["charging_state"] = state
		}
	case readDoors:
		data := v.GetClosuresState()
		load(data, data.GetTimestamp(), "vehicle_state", "door_open_driver_front:df door_open_driver_rear:dr door_open_passenger_front:pf door_open_passenger_rear:pr door_open_trunk_front:ft door_open_trunk_rear:rt window_open_driver_front:fd_window window_open_driver_rear:rd_window window_open_passenger_front:fp_window window_open_passenger_rear:rp_window locked is_user_present")
		switch status := tag(data.GetSentryModeState()); status {
		case "Idle", "Armed", "Aware", "Panic", "Quiet":
			row["sentry_mode"] = true
		case "Off":
			row["sentry_mode"] = false
		}
	case readSoftware:
		data := v.GetSoftwareUpdateState()
		if data == nil || data.GetStatus() == nil {
			return nil
		}
		phase := map[string]string{
			"Available": "available", "DownloadingWifiWait": "downloading_wifi_wait",
			"Downloading": "downloading", "Scheduled": "scheduled", "Installing": "installing",
		}[tag(data.GetStatus())]
		if phase == "" {
			return nil
		}
		load(data, data.GetTimestamp(), "vehicle_state", "version download_perc install_perc")
		row["status"] = phase
		row = map[string]any{"software_update": row}
	case readMedia:
		data := v.GetMediaState()
		if data == nil || data.GetOptionalMediaPlaybackStatus() == nil {
			return nil
		}
		if data.GetOptionalRemoteControlEnabled() != nil && !data.GetRemoteControlEnabled() {
			return nil
		}
		load(data, data.GetTimestamp(), "vehicle_state", "now_playing_artist now_playing_title audio_volume audio_volume_max")
		switch data.GetMediaPlaybackStatus() {
		case car.MediaPlaybackStatus_Playing:
			row["audio_playback_status"] = "playing"
		case car.MediaPlaybackStatus_Paused:
			row["audio_playback_status"] = "paused"
		case car.MediaPlaybackStatus_Stopped:
			row["audio_playback_status"] = "idle"
		default:
			return nil
		}
		row = map[string]any{"media_info": row}
	case readTires:
		data := v.GetTirePressureState()
		load(data, data.GetTimestamp(), "vehicle_state", "tpms_pressure_fl tpms_pressure_fr tpms_pressure_rl tpms_pressure_rr tpms_hard_warning_fl tpms_hard_warning_fr tpms_hard_warning_rl tpms_hard_warning_rr tpms_soft_warning_fl tpms_soft_warning_fr tpms_soft_warning_rl tpms_soft_warning_rr")
		for corner, date := range map[string]*timestamppb.Timestamp{
			"fl": data.GetTpmsLastSeenPressureTimeFl(), "fr": data.GetTpmsLastSeenPressureTimeFr(),
			"rl": data.GetTpmsLastSeenPressureTimeRl(), "rr": data.GetTpmsLastSeenPressureTimeRr()} {
			if when := timestamp(date); when > 0 {
				row["tpms_last_seen_pressure_time_"+corner] = when
			}
		}
	}
	if section == "" || stamp == 0 || len(row) == 0 {
		return nil
	}
	row["timestamp"] = stamp
	out, err := json.Marshal(map[string]any{section: row})
	if err != nil {
		return nil
	}
	return out
}

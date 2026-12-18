// Read-only, foreground-only model configuration for the studio.
// The pinned Tesla SDK has no StateCategory for configuration. The public
// tesla-protocol 6.3.2 schema from Teslemetry describes GetVehicleConfig
// on GetVehicleData (field 6) and VehicleData.vehicle_config (field 7).
// Keep the signed transport and response checks in Tesla's existing SDK.
// No generic query, write path or arbitrary bytes are exposed to Swift.
package main

import (
	"context"
	"encoding/json"

	"github.com/teslamotors/vehicle-command/pkg/connector"
	"github.com/teslamotors/vehicle-command/pkg/protocol"
	car "github.com/teslamotors/vehicle-command/pkg/protocol/protobuf/carserver"
	"github.com/teslamotors/vehicle-command/pkg/vehicle"
	"google.golang.org/protobuf/encoding/protowire"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"
)

func designRequest() []byte {
	q := new(car.GetVehicleData)
	q.ProtoReflect().SetUnknown(protowire.AppendBytes(protowire.AppendTag(nil, 6, protowire.BytesType), nil))
	action := &car.Action{ActionMsg: &car.Action_VehicleAction{VehicleAction: &car.VehicleAction{
		VehicleActionMsg: &car.VehicleAction_GetVehicleData{GetVehicleData: q},
	}}}
	data, err := proto.Marshal(action)
	if err != nil {
		return nil
	}
	return data
}

func readDesignState(ctx context.Context, v *vehicle.Vehicle) []byte {
	q := designRequest()
	if len(q) == 0 {
		return nil
	}
	reply, err := v.Send(ctx, protocol.DomainInfotainment, q, connector.AuthMethodGCM)
	if err != nil || len(reply) > nearbyLimit {
		return nil
	}
	var result car.Response
	if proto.Unmarshal(reply, &result) != nil || result.GetActionStatus().GetResult() != car.OperationStatus_E_OPERATIONSTATUS_OK || result.GetVehicleData() == nil {
		return nil
	}
	return projectDesign(result.GetVehicleData())
}

// Read only known, length-delimited attributes. Unknown fields, including
// identifiers, never cross the process bridge. Invalid lengths fail closed.
func designFields(b []byte, visit func(protowire.Number, []byte)) bool {
	for len(b) > 0 {
		number, kind, tagLen := protowire.ConsumeTag(b)
		if tagLen < 0 || kind == protowire.StartGroupType || kind == protowire.EndGroupType {
			return false
		}
		b = b[tagLen:]
		n := protowire.ConsumeFieldValue(number, kind, b)
		if n < 0 {
			return false
		}
		if number == 200 && kind != protowire.VarintType {
			return false
		}
		if kind == protowire.BytesType {
			item, length := protowire.ConsumeBytes(b)
			if length != n {
				return false
			}
			visit(number, item)
		}
		if kind == protowire.VarintType && number == 200 {
			on, l := protowire.ConsumeVarint(b)
			if l != 1 || on > 1 {
				return false
			}
			visit(number, []byte{byte(on)})
		}
		b = b[n:]
	}
	return true
}

var wheelCodes = map[protowire.Number]string{
	4: "ZeroG20Gunpowder", 5: "Pinwheel18", 6: "Pinwheel18CapKit", 7: "Stiletto19", 8: "Stiletto20",
	9: "Stiletto20DarkStaggered", 10: "Stiletto20DarkSquare", 11: "Gemini19Square", 12: "Gemini19Staggered",
	15: "Apollo19", 16: "Apollo19CapKit", 33: "AeroTurbine19", 50: "PinwheelRefresh18", 51: "StilettoRefresh19",
	52: "UberTurbine20Gunpowder", 53: "Glider18", 54: "Helix19", 56: "Wishbone20Staggered", 60: "Apollo19MetallicShadow", 61: "Wishbone19Staggered",
}
var paintCodes = map[protowire.Number]string{
	4: "RedMulticoat", 5: "SolidBlack", 6: "SilverMetallic", 7: "MidnightSilver", 8: "DeepBlue", 9: "PearlWhite",
	11: "Black", 12: "White", 13: "Silver", 14: "Grey", 15: "Blue", 16: "Green", 17: "Brown", 18: "Pearl",
	19: "SigRed", 20: "Red", 21: "SteelGrey", 22: "MetallicBlack", 23: "TitaniumCopper", 24: "SignatureBlue",
	25: "MidnightCherryRed", 26: "Quicksilver", 27: "UltraRed", 28: "StealthGrey", 29: "LunarSilver", 30: "GlacierBlue",
	31: "DiamondBlack", 32: "FrostBlue", 33: "SilkRoadSilver", 34: "MarineBlue", 35: "GarnetRed", 36: "CoastalBlue",
}

func projectDesign(data *car.VehicleData) []byte {
	if data == nil {
		return nil
	}
	raw := data.ProtoReflect().GetUnknown()
	var config []byte
	matches := 0
	if len(raw) > nearbyLimit || !designFields(raw, func(n protowire.Number, value []byte) {
		if n == 7 {
			config = value
			matches++
		}
	}) || matches != 1 {
		return nil
	}
	row := map[string]any{}
	var stamp int64
	valid := true
	seen := map[protowire.Number]bool{}
	ok := designFields(config, func(n protowire.Number, b []byte) {
		switch n {
		case 9, 11, 13, 27, 28, 35, 146, 200:
			if seen[n] {
				valid = false
				return
			}
			seen[n] = true
		default:
			return
		}
		one := func(key string, labels map[protowire.Number]string) {
			code, t, h := protowire.ConsumeTag(b)
			if h < 0 || t != protowire.BytesType {
				return
			}
			value, l := protowire.ConsumeBytes(b[h:])
			if l < 0 || l+h != len(b) || len(value) != 0 {
				return
			}
			if text, found := labels[code]; found {
				row[key] = text
			}
		}
		switch n {
		case 9:
			one("wheel_type", wheelCodes)
		case 11:
			one("spoiler_type", map[protowire.Number]string{1: "None", 2: "Passive", 3: "Active"})
		case 13:
			one("exterior_color", paintCodes)
		case 27:
			t := new(timestamppb.Timestamp)
			if proto.Unmarshal(b, t) == nil {
				stamp = timestamp(t)
			}
		case 28:
			one("interior_trim_type", map[protowire.Number]string{4: "Black", 5: "White", 6: "Black", 7: "White", 8: "Black", 9: "White", 10: "Cream", 12: "Cream", 13: "White", 14: "Black", 15: "Cream", 16: "White", 17: "Black", 18: "Grey"})
		case 35:
			one("exterior_trim_type", map[protowire.Number]string{3: "Chrome", 4: "SatinBlack"})
		case 146:
			if len(b) == 7 && b[0] == '#' {
				b = b[1:]
			}
			if len(b) != 6 {
				return
			}
			for _, c := range b {
				if !(c >= 'a' && c <= 'f' || c >= 'A' && c <= 'F' || c >= '0' && c <= '9') {
					return
				}
			}
			row["paint_color_override"] = "#" + string(b)
		case 200:
			if len(b) == 1 && b[0] < 2 {
				row["wheel_caps_on"] = b[0] == 1
			}
		}
	})
	if !ok || !valid || len(row) == 0 {
		return nil
	}
	// Static options have a different freshness contract from moving
	// readings. Missing timestamps must never update a live data clock.
	if stamp > 0 {
		row["timestamp"] = stamp
	}
	output, err := json.Marshal(map[string]any{"vehicle_config": row})
	if err != nil {
		return nil
	}
	return output
}

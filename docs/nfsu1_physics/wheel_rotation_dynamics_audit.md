# Wheel rotation state and angular dynamics

Дата: 2027-01-02  
Бинарник: `Speed.exe`, SHA-256 `1b232d7a5bcf3d2fe8e1f816f8af185308f450280de1edaf8ce8f933f83ebbf6`.

## 1. Component identity and state interface

`0x586350` constructs class `TwoWheelAckermanSteering`:
- vtable: `0x6B9504`;
- object short name: `Wheel`;
- constructor stores four pointers at `+0x14/+0x18/+0x1C/+0x20);
- state count, vtable slot `+0x04`: `0x586190`, returns 2;
- state getter, slot `+0x08`: `0x5861A0`, copies `+0x24/+0x28);
- state setter, slot `+0x10`: `0x5861C0`, writes `+0x24/+0x28);
- derivative builder, slot `+0x18`: `0x586BE0`;
- update/transform refresh, slot `+0x1C`: `0x586810`.

The two integrated states are operationally:
- `wheel+0x24`: rotation angle, because its derivative is `wheel+0x28) and `0x586810` builds a rotation transform from it;
- `wheel+0x28`: angular velocity, because it is used in longitudinal slip and is differentiated by `0x586BE0`.

This is wheel rotation state, not a confirmed steering-rack angle. The class name contains Ackerman steering, but these two state channels specifically follow rotational kinematics.

## 2. Confirmed derivative equations

`0x586BE0` writes:
```
dtheta = wheel[+0x28]

T_half = 0.5 * (wheel[+0x108]
                - ContactParam[+0x10] * wheel[+0x118]
                + wheel[+0x114])
wheel[+0x114] = T_half

domega = (T_half
          - 0.002 * Surface[surface_index][+0x04] * wheel[+0x28]
          - 0.1 * wheel[+0x16C] * wheel[+0x28])
         / wheel[+0x2C]
```

Interpretation of the terms:
- `wheel+0x108`: drive/brake torque-like accumulator from drivetrain and wheel control;
- `ContactParam+0x10`: effective rolling radius/lever arm; it also converts wheel angular velocity to longitudinal speed and divides the low-slip longitudinal force;
- `wheel+0x118`: longitudinal tire force;
- `wheel+0x114`: half-step/feedback torque accumulator updated by this method;
- `Surface[+0x04]`: material coefficient;
- `wheel+0x16C`: additional rotational damping parameter;
- `wheel+0x2C`: denominator with inertia-like role.

The equation is directly supported by the x87 instruction sequence. Names such as inertia and damping are functional interpretations; SI units and calibration are not established.

## 3. Lock and low-slip corrections

- If `wheel+0x10C != 0`, the angular-acceleration output is forced to zero.
- If `wheel+0x154 == 0` (not in sliding branch) and `dt > 0.001`, an additional correction is subtracted:
```
domega -= wheel[+0x160] / (ContactParam[+0x10] * dt)
```
- The correction is not applied in the sliding branch.
- The generic component integrator `0x46AE90` then integrates the two values with explicit Euler and the adaptive substep from `0x477910`.

## 4. Wheel transform refresh

`0x586810` reads `wheel+0x24` and rebuilds the wheel's transform/matrix using the trigonometric helper `0x564900`. It also applies state/lock checks to `wheel+0x28). This supports interpreting `+0x24` as wheel rotation angle rather than steering rack position.

## 5. Remaining unknowns

- SI units and exact calibration of `wheel+0x2C) and `wheel+0x16C);
- exact physical meaning of `wheel+0x114) feedback accumulator;
- full source and unit conversion of ContactParam;
- whether the Ackerman class's name refers to an additional steering transform beyond the wheel spin state captured here.

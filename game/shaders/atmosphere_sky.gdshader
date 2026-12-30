shader_type sky;

uniform vec4 sky_top_color : source_color = vec4(0.18, 0.29, 0.43, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.72, 0.76, 0.78, 1.0);
uniform vec4 ground_color : source_color = vec4(0.12, 0.11, 0.10, 1.0);
uniform vec3 sun_direction = vec3(0.0, 0.6, 0.8);
uniform vec3 moon_direction = vec3(-0.5, 0.4, 0.7);
uniform vec4 sun_color : source_color = vec4(1.0, 0.94, 0.84, 1.0);
uniform vec4 moon_color : source_color = vec4(0.65, 0.75, 1.0, 1.0);
uniform float sun_size_degrees : hint_range(0.1, 8.0, 0.1) = 1.2;
uniform float moon_size_degrees : hint_range(0.1, 8.0, 0.1) = 1.0;
uniform float sun_intensity : hint_range(0.0, 4.0, 0.01) = 1.25;
uniform float moon_intensity : hint_range(0.0, 2.0, 0.01) = 0.0;
uniform float star_density : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float star_brightness : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float star_visibility : hint_range(0.0, 1.0, 0.01) = 0.0;

float hash31(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

void sky() {
    vec3 direction = normalize(EYEDIR);
    float sky_gradient = smoothstep(-0.12, 0.58, direction.y);
    vec3 sky_color = mix(sky_horizon_color.rgb, sky_top_color.rgb, sky_gradient);
    float ground_mask = 1.0 - smoothstep(-0.06, 0.02, direction.y);
    sky_color = mix(sky_color, ground_color.rgb, ground_mask);

    float sun_dot = dot(direction, normalize(sun_direction));
    float sun_disk = smoothstep(
        cos(radians(sun_size_degrees * 1.2)),
        cos(radians(sun_size_degrees * 0.8)),
        sun_dot
    );
    sun_disk *= step(0.001, sun_intensity) * step(0.0, sun_direction.y);
    sky_color = mix(sky_color, sun_color.rgb * sun_intensity, sun_disk);

    float moon_dot = dot(direction, normalize(moon_direction));
    float moon_disk = smoothstep(
        cos(radians(moon_size_degrees * 1.2)),
        cos(radians(moon_size_degrees * 0.8)),
        moon_dot
    );
    moon_disk *= step(0.001, moon_intensity) * step(0.0, moon_direction.y);
    sky_color = mix(sky_color, moon_color.rgb * moon_intensity, moon_disk);

    vec3 cell = floor(direction * 160.0);
    vec3 local_position = fract(direction * 160.0) - 0.5;
    vec3 star_position = vec3(
        hash31(cell + vec3(1.0, 0.0, 0.0)),
        hash31(cell + vec3(0.0, 1.0, 0.0)),
        hash31(cell + vec3(0.0, 0.0, 1.0))
    ) - 0.5;
    float star_distance = length(local_position - star_position);
    float star_shape = 1.0 - smoothstep(0.008, 0.035, star_distance);
    float star_chance = step(1.0 - star_density * 0.025, hash31(cell));
    float stars = star_shape * star_chance * star_visibility * step(0.0, direction.y);
    sky_color += vec3(stars * star_brightness);

    COLOR = sky_color;
}
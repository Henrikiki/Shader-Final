// Lava incandescente com ondulação e fluxo para frente
// Unity Universal Render Pipeline (URP) - HLSL, iluminado, para objetos 3D
Shader "Custom/LavaGlow"
{
    Properties
    {
        [Header(Texturas)]
        [MainTexture] _BaseMap ("Textura da Rocha (RGB)", 2D) = "white" {}
        _RockTint ("Tom da Rocha", Color) = (1, 1, 1, 1)
        _BumpStrength ("Relevo da Rocha", Range(0, 3)) = 1
        _NoiseTex ("Textura de Ruido (opcional)", 2D) = "gray" {}
        _UseNoiseTex ("Usar Textura de Ruido", Range(0,1)) = 0

        [Header(Cores)]
        _HotColor ("Cor Quente", Color) = (1.0, 0.35, 0.0, 1)
        _CoreColor ("Cor do Nucleo", Color) = (1.0, 0.9, 0.4, 1)
        [HDR] _EmissionTint ("Tint da Emissao (HDR)", Color) = (4, 1.5, 0.3, 1)
        _EmissionStrength ("Forca da Incandescencia", Range(0, 10)) = 3

        [Header(Fluxo)]
        _FlowDirection ("Direcao do Fluxo (XY)", Vector) = (0, 1, 0, 0)
        _FlowSpeed ("Velocidade do Fluxo", Range(0, 3)) = 0.4
        _NoiseScale ("Escala do Ruido", Range(0.5, 20)) = 4
        _Distortion ("Distorcao / Ondulacao", Range(0, 1)) = 0.35

        [Header(Pulsar)]
        _PulseSpeed ("Velocidade do Pulso", Range(0, 5)) = 1.2
        _PulseAmount ("Intensidade do Pulso", Range(0, 1)) = 0.3

        [Header(Crosta)]
        _CrustThreshold ("Limiar da Crosta", Range(0, 1)) = 0.55
        _CrustSoftness ("Suavidade da Crosta", Range(0.01, 0.5)) = 0.12

        [Header(Ondas na Malha)]
        _WaveHeight ("Altura das Ondas", Range(0, 0.5)) = 0.05
        _WaveFrequency ("Frequencia das Ondas", Range(0, 10)) = 2
        _WaveSpeed ("Velocidade das Ondas", Range(0, 5)) = 1

        [Header(Superficie)]
        _Smoothness ("Suavidade", Range(0,1)) = 0.3
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "Queue"="Geometry" "RenderPipeline"="UniversalPipeline" }
        LOD 300

        HLSLINCLUDE
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

        TEXTURE2D(_BaseMap);  SAMPLER(sampler_BaseMap);
        TEXTURE2D(_NoiseTex); SAMPLER(sampler_NoiseTex);

        CBUFFER_START(UnityPerMaterial)
            float4 _BaseMap_ST;
            float4 _NoiseTex_ST;
            float4 _RockTint;
            float  _BumpStrength;
            float  _UseNoiseTex;
            float4 _HotColor, _CoreColor, _EmissionTint;
            float  _EmissionStrength;
            float4 _FlowDirection;
            float  _FlowSpeed, _NoiseScale, _Distortion;
            float  _PulseSpeed, _PulseAmount;
            float  _CrustThreshold, _CrustSoftness;
            float  _WaveHeight, _WaveFrequency, _WaveSpeed;
            float  _Smoothness;
        CBUFFER_END

        float2 FlowDir() { return normalize(_FlowDirection.xy + float2(1e-5, 1e-5)); }

        // Deslocamento dos vértices: ondas que andam na direção do fluxo
        float3 DisplaceVertex(float3 posOS, float3 normalOS, float2 uv)
        {
            float2 dir = FlowDir();
            float t = _Time.y * _WaveSpeed;
            float2 p = uv * _WaveFrequency;
            float wave = sin(dot(p, dir) * 6.2831 - t) * 0.6
                       + sin(dot(p, float2(-dir.y, dir.x)) * 4.0 + t * 0.7) * 0.4;
            return posOS + normalOS * wave * _WaveHeight;
        }
        ENDHLSL

        // ---------------- Passe principal (iluminado) ----------------
        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float4 tangentOS  : TANGENT;
                float2 uv         : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3 normalWS   : TEXCOORD2;
                float4 tangentWS  : TEXCOORD3;
                float  fogFactor  : TEXCOORD4;
            };

            // ---------- Ruído procedural ----------
            float2 hash2(float2 p)
            {
                p = float2(dot(p, float2(127.1, 311.7)), dot(p, float2(269.5, 183.3)));
                return -1.0 + 2.0 * frac(sin(p) * 43758.5453);
            }

            float gradientNoise(float2 p)
            {
                float2 i = floor(p);
                float2 f = frac(p);
                float2 u = f * f * (3.0 - 2.0 * f);
                float a = dot(hash2(i + float2(0,0)), f - float2(0,0));
                float b = dot(hash2(i + float2(1,0)), f - float2(1,0));
                float c = dot(hash2(i + float2(0,1)), f - float2(0,1));
                float d = dot(hash2(i + float2(1,1)), f - float2(1,1));
                return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y) * 0.5 + 0.5;
            }

            float fbm(float2 p)
            {
                float v = 0.0, amp = 0.5;
                [unroll] for (int k = 0; k < 5; k++)
                {
                    v += amp * gradientNoise(p);
                    p = p * 2.03 + float2(1.7, 9.2);
                    amp *= 0.5;
                }
                return v;
            }

            float sampleNoise(float2 uv)
            {
                float proc = fbm(uv);
                float tex = SAMPLE_TEXTURE2D(_NoiseTex, sampler_NoiseTex, uv * 0.25).r;
                return lerp(proc, tex, _UseNoiseTex);
            }

            Varyings vert(Attributes IN)
            {
                Varyings OUT;
                float3 pos = DisplaceVertex(IN.positionOS.xyz, IN.normalOS, IN.uv);
                VertexPositionInputs vp = GetVertexPositionInputs(pos);
                VertexNormalInputs vn = GetVertexNormalInputs(IN.normalOS, IN.tangentOS);
                OUT.positionCS = vp.positionCS;
                OUT.positionWS = vp.positionWS;
                OUT.normalWS   = vn.normalWS;
                OUT.tangentWS  = float4(vn.tangentWS, IN.tangentOS.w * GetOddNegativeScale());
                OUT.uv         = TRANSFORM_TEX(IN.uv, _BaseMap);
                OUT.fogFactor  = ComputeFogFactor(vp.positionCS.z);
                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                float2 dir = FlowDir();
                float t = _Time.y * _FlowSpeed;
                float2 uv = IN.uv * _NoiseScale;

                // Domain warping: distorce as UVs com ruído que também flui
                float2 warp = float2(
                    sampleNoise(uv + dir * t * 0.5 + float2(0.0, 3.1)),
                    sampleNoise(uv + dir * t * 0.5 + float2(5.2, 1.3)));
                float2 flowUV = uv + (warp - 0.5) * _Distortion * 2.0 - dir * t;

                float n1 = sampleNoise(flowUV);
                float n2 = sampleNoise(flowUV * 1.7 - dir * t * 0.6 + 7.3);
                float heat = saturate(n1 * 0.65 + n2 * 0.35);

                float pulse = 1.0 + sin(_Time.y * _PulseSpeed + heat * 6.2831) * _PulseAmount;
                float crack = smoothstep(_CrustThreshold - _CrustSoftness, _CrustThreshold + _CrustSoftness, heat);
                float core  = smoothstep(0.75, 1.0, heat);

                // Textura da rocha: crosta que também escorre devagar
                float2 rockUV = IN.uv + (warp - 0.5) * 0.03 - dir * t * 0.1;
                float3 rock = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, rockUV).rgb * _RockTint.rgb;

                // Relevo 3D a partir do brilho da textura (normal map aproximado)
                float2 texel = float2(0.002, 0.002);
                float hC = Luminance(rock);
                float hX = Luminance(SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, rockUV + float2(texel.x, 0)).rgb);
                float hY = Luminance(SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, rockUV + float2(0, texel.y)).rgb);
                float3 nTS = normalize(float3((hC - hX) * _BumpStrength * 10.0,
                                              (hC - hY) * _BumpStrength * 10.0, 1.0));
                nTS = normalize(lerp(nTS, float3(0, 0, 1), crack)); // lava líquida é lisa

                float3 nWS0 = normalize(IN.normalWS);
                float3 tWS  = normalize(IN.tangentWS.xyz);
                float3 bWS  = cross(nWS0, tWS) * IN.tangentWS.w;
                float3 normalWS = normalize(mul(nTS, float3x3(tWS, bWS, nWS0)));

                float3 hot = lerp(_HotColor.rgb, _CoreColor.rgb, core);

                InputData inputData = (InputData)0;
                inputData.positionWS = IN.positionWS;
                inputData.normalWS = normalWS;
                inputData.viewDirectionWS = GetWorldSpaceNormalizeViewDir(IN.positionWS);
                inputData.shadowCoord = TransformWorldToShadowCoord(IN.positionWS);
                inputData.fogCoord = IN.fogFactor;
                inputData.bakedGI = SampleSH(normalWS);
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(IN.positionCS);
                inputData.shadowMask = half4(1, 1, 1, 1);

                SurfaceData s = (SurfaceData)0;
                s.albedo     = lerp(rock, hot * 0.3, crack);
                s.metallic   = 0;
                s.specular   = 0;
                s.smoothness = lerp(_Smoothness * 0.3, _Smoothness, crack);
                s.normalTS   = nTS;
                s.occlusion  = 1;
                s.emission   = hot * _EmissionTint.rgb * crack * _EmissionStrength * pulse;
                s.alpha      = 1;

                half4 color = UniversalFragmentPBR(inputData, s);
                color.rgb = MixFog(color.rgb, inputData.fogCoord);
                return color;
            }
            ENDHLSL
        }

        // ---------------- Sombras ----------------
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode"="ShadowCaster" }
            ZWrite On ZTest LEqual ColorMask 0

            HLSLPROGRAM
            #pragma vertex vertShadow
            #pragma fragment fragShadow
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            float3 _LightDirection;

            struct A { float4 positionOS : POSITION; float3 normalOS : NORMAL; float2 uv : TEXCOORD0; };
            struct V { float4 positionCS : SV_POSITION; };

            V vertShadow(A IN)
            {
                V OUT;
                float3 pos = DisplaceVertex(IN.positionOS.xyz, IN.normalOS, IN.uv);
                float3 posWS = TransformObjectToWorld(pos);
                float3 nWS = TransformObjectToWorldNormal(IN.normalOS);
                float4 cs = TransformWorldToHClip(ApplyShadowBias(posWS, nWS, _LightDirection));
                #if UNITY_REVERSED_Z
                    cs.z = min(cs.z, UNITY_NEAR_CLIP_VALUE);
                #else
                    cs.z = max(cs.z, UNITY_NEAR_CLIP_VALUE);
                #endif
                OUT.positionCS = cs;
                return OUT;
            }
            half4 fragShadow(V IN) : SV_Target { return 0; }
            ENDHLSL
        }

        // ---------------- Profundidade ----------------
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ZWrite On ColorMask R

            HLSLPROGRAM
            #pragma vertex vertDepth
            #pragma fragment fragDepth

            struct A { float4 positionOS : POSITION; float3 normalOS : NORMAL; float2 uv : TEXCOORD0; };
            struct V { float4 positionCS : SV_POSITION; };

            V vertDepth(A IN)
            {
                V OUT;
                OUT.positionCS = TransformObjectToHClip(DisplaceVertex(IN.positionOS.xyz, IN.normalOS, IN.uv));
                return OUT;
            }
            half4 fragDepth(V IN) : SV_Target { return 0; }
            ENDHLSL
        }
    }
    FallBack "Hidden/Universal Render Pipeline/FallbackError"
}

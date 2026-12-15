# Genera las variantes del logo de Hotel Paraíso a partir del original.
# Uso (desde la raíz del repo, con Pillow y numpy instalados):
#   python Marca/generar_variantes.py
from pathlib import Path

import numpy as np
from PIL import Image

RAIZ = Path(__file__).resolve().parent.parent
ORIGINAL = RAIZ / "Marca" / "logo-hotel-paraiso-original.webp"
FRONTENDS = [RAIZ / "frontend" / "hotel-admin", RAIZ / "frontend" / "hotel-cliente"]
BLANCO = (255, 255, 255, 255)
VERDE = "#1f5f2e"

# El original es 1536x1024 con fondo transparente; el símbolo termina antes del texto
LIMITE_SIMBOLO = 717


def recortar(img: Image.Image, umbral: int = 60) -> Image.Image:
    alfa = np.array(img)[:, :, 3]
    ys, xs = np.where(alfa > umbral)
    return img.crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))


def escalar_ancho(img: Image.Image, ancho: int) -> Image.Image:
    alto = round(img.height * ancho / img.width)
    return img.resize((ancho, alto), Image.LANCZOS)


def centrar(img: Image.Image, lienzo: tuple[int, int], ocupacion: float, fondo=BLANCO) -> Image.Image:
    # Ajusta la imagen dentro del lienzo usando la fracción indicada del lado menor
    w, h = lienzo
    escala = min(w * ocupacion / img.width, h * ocupacion / img.height)
    pieza = img.resize((max(1, round(img.width * escala)), max(1, round(img.height * escala))), Image.LANCZOS)
    base = Image.new("RGBA", lienzo, fondo)
    base.alpha_composite(pieza, ((w - pieza.width) // 2, (h - pieza.height) // 2))
    return base


def circular(img: Image.Image) -> Image.Image:
    lado = img.width
    mascara = Image.new("L", (lado * 4, lado * 4), 0)
    from PIL import ImageDraw

    ImageDraw.Draw(mascara).ellipse((0, 0, lado * 4 - 1, lado * 4 - 1), fill=255)
    mascara = mascara.resize((lado, lado), Image.LANCZOS)
    salida = Image.new("RGBA", (lado, lado), (0, 0, 0, 0))
    salida.paste(img, (0, 0), mascara)
    return salida


def main() -> None:
    original = Image.open(ORIGINAL).convert("RGBA")
    completo = recortar(original)
    simbolo = recortar(original.crop((0, 0, original.width, LIMITE_SIMBOLO)))

    # Copias base dentro de Marca/
    escalar_ancho(completo, 1200).save(RAIZ / "Marca" / "logo-hotel-paraiso.png", optimize=True)
    centrar(simbolo, (1024, 1024), 0.9, (0, 0, 0, 0)).save(RAIZ / "Marca" / "simbolo-hotel-paraiso.png", optimize=True)

    for front in FRONTENDS:
        publico = front / "public"
        (publico / "brand").mkdir(parents=True, exist_ok=True)
        escalar_ancho(completo, 720).save(publico / "brand" / "logo-hotel-paraiso.png", optimize=True)
        escalar_ancho(simbolo, 320).save(publico / "brand" / "simbolo-hotel-paraiso.png", optimize=True)

        # Íconos web: símbolo sobre blanco, con margen para la zona segura "maskable"
        for lado in (180, 192, 512):
            centrar(simbolo, (lado, lado), 0.74).save(publico / "icons" / f"hotel-{lado}.png", optimize=True)
        favicon = centrar(simbolo, (256, 256), 0.98, (0, 0, 0, 0))
        favicon.resize((64, 64), Image.LANCZOS).save(publico / "icons" / "favicon-64.png", optimize=True)
        favicon.save(publico / "favicon.ico", sizes=[(16, 16), (32, 32), (48, 48)])

        # Android: se regeneran con el mismo tamaño que traía cada recurso
        res = front / "android" / "app" / "src" / "main" / "res"
        if not res.exists():
            continue
        for png in res.glob("mipmap-*/ic_launcher*.png"):
            lado = Image.open(png).width
            if png.stem == "ic_launcher_foreground":
                # Capa frontal del ícono adaptativo: la zona segura es el 66 % central
                centrar(simbolo, (lado, lado), 0.6, (0, 0, 0, 0)).save(png, optimize=True)
            elif png.stem == "ic_launcher_round":
                circular(centrar(simbolo, (lado, lado), 0.7)).save(png, optimize=True)
            else:
                centrar(simbolo, (lado, lado), 0.8).save(png, optimize=True)
        for png in res.glob("drawable*/splash.png"):
            w, h = Image.open(png).size
            centrar(completo, (w, h), 0.62).convert("RGB").save(png, optimize=True)
        (res / "values" / "ic_launcher_background.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            '    <color name="ic_launcher_background">#FFFFFF</color>\n</resources>\n',
            encoding="utf-8",
        )

    # Logo del tiquete PDF (se embebe en Hotel.Api)
    recursos = RAIZ / "Hotel.Api" / "Recursos"
    recursos.mkdir(exist_ok=True)
    escalar_ancho(completo, 600).save(recursos / "logo-hotel-paraiso.png", optimize=True)


if __name__ == "__main__":
    main()

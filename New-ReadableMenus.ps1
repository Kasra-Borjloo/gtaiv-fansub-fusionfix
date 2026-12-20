param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Destination
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class FusionFixMenuResources
{
    const string TextType = "ASISETTINGS_TEXT";
    delegate bool LanguageCallback(IntPtr module, IntPtr type, IntPtr name, ushort language, IntPtr data);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr LoadLibraryEx(string path, IntPtr file, uint flags);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool FreeLibrary(IntPtr module);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool EnumResourceLanguages(IntPtr module, string type, string name, LanguageCallback callback, IntPtr data);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindResourceEx(IntPtr module, string type, string name, ushort language);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr LoadResource(IntPtr module, IntPtr resource);
    [DllImport("kernel32.dll")]
    static extern IntPtr LockResource(IntPtr resource);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint SizeofResource(IntPtr module, IntPtr resource);

    public static KeyValuePair<ushort, byte[]> Read(string path, string name)
    {
        IntPtr module = LoadLibraryEx(path, IntPtr.Zero, 0x22);
        if (module == IntPtr.Zero) throw new Win32Exception();
        try
        {
            var languages = new List<ushort>();
            LanguageCallback collect = (h, t, n, lang, p) => { languages.Add(lang); return true; };
            if (!EnumResourceLanguages(module, TextType, name, collect, IntPtr.Zero)) throw new Win32Exception();
            if (languages.Count != 1) throw new InvalidOperationException("Expected one language variant for " + name);
            ushort language = languages[0];
            IntPtr resource = FindResourceEx(module, TextType, name, language);
            if (resource == IntPtr.Zero) throw new Win32Exception();
            IntPtr loaded = LoadResource(module, resource);
            if (loaded == IntPtr.Zero) throw new Win32Exception();
            byte[] bytes = new byte[SizeofResource(module, resource)];
            Marshal.Copy(LockResource(loaded), bytes, 0, bytes.Length);
            return new KeyValuePair<ushort, byte[]>(language, bytes);
        }
        finally { FreeLibrary(module); }
    }

    public static void WriteCopy(string source, string destination, byte[] original, byte[] replacement)
    {
        if (replacement.Length > original.Length)
            throw new InvalidOperationException("The replacement won't fit in the text resource.");
        byte[] file = System.IO.File.ReadAllBytes(source);
        Span<byte> data = file.AsSpan();
        int offset = data.IndexOf(original);
        if (offset < 0 || data.Slice(offset + 1).IndexOf(original) >= 0)
            throw new InvalidOperationException("The original resource bytes are not unique in the file.");
        if (!IsInResourceSection(file, offset, original.Length))
            throw new InvalidOperationException("The original text does not lie in the PE resource section.");
        Span<byte> resource = data.Slice(offset, original.Length);
        resource.Fill(0x20);
        replacement.AsSpan().CopyTo(resource);
        using (var output = new System.IO.FileStream(destination, System.IO.FileMode.CreateNew))
            output.Write(file, 0, file.Length);
    }

    static bool IsInResourceSection(byte[] file, int offset, int size)
    {
        int pe = BitConverter.ToInt32(file, 0x3c);
        if (pe < 0 || pe > file.Length - 24 || BitConverter.ToUInt32(file, pe) != 0x4550)
            return false;
        int count = BitConverter.ToUInt16(file, pe + 6);
        int sections = pe + 24 + BitConverter.ToUInt16(file, pe + 20);
        if (sections > file.Length - count * 40) return false;
        for (int i = 0; i < count; i++)
        {
            int entry = sections + i * 40;
            string name = System.Text.Encoding.ASCII.GetString(file, entry, 8).TrimEnd('\0');
            if (name != ".rsrc") continue;
            long start = BitConverter.ToUInt32(file, entry + 20);
            long end = start + BitConverter.ToUInt32(file, entry + 16);
            return start <= offset && (long)offset + size <= end && end <= file.Length;
        }
        return false;
    }
}
'@

$sourcePath = (Resolve-Path -LiteralPath $Source).ProviderPath
$destinationPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
if (Test-Path -LiteralPath $destinationPath) { throw 'The destination already exists.' }

$english = [FusionFixMenuResources]::Read($sourcePath, 'EN')
$russian = [FusionFixMenuResources]::Read($sourcePath, 'RU')
$expected = [Convert]::ToBase64String($english.Value)
if ($expected -eq [Convert]::ToBase64String($russian.Value)) { throw 'The Russian resource already uses English.' }
$null = [Text.Encoding]::UTF8.GetString($english.Value) | ConvertFrom-Json

[FusionFixMenuResources]::WriteCopy($sourcePath, $destinationPath, $russian.Value, $english.Value)
$patched = [FusionFixMenuResources]::Read($destinationPath, 'RU')
if ([Text.Encoding]::UTF8.GetString($patched.Value).TrimEnd(' ') -cne [Text.Encoding]::UTF8.GetString($english.Value).TrimEnd(' ')) {
    throw 'The patched menu resource did not match the English resource.'
}
Get-Item -LiteralPath $destinationPath | Select-Object Name, Length

import hashlib
import os
import firebase_admin
from firebase_admin import credentials, firestore

# Package name matching the app in Google Play & Firebase
PACKAGE_NAME = "com.arjan.teacher_app"
SECRET_KEY = "ARJAN_SECRET_KEY"

# Initialize Firebase Admin SDK
if not firebase_admin._apps:
    cred = credentials.Certificate("serviceAccountKey.json")
    firebase_admin.initialize_app(cred)

db = firestore.client()

def generate_activation_code(school_code, user_name, user_phone, device_id):
    """
    Generate activation code payload:
    Package Name + School Code + Phone + Name + Device ID
    """
    clean_school = school_code.strip().upper()
    clean_name = user_name.strip().lower()
    clean_phone = user_phone.strip().replace(" ", "")
    clean_device = device_id.strip().upper()

    # Exclusive hashing string structure for Tawassol App
    base_string = f"{PACKAGE_NAME}-{clean_school}-{clean_phone}-{clean_name}-{clean_device}-{SECRET_KEY}"
    bytes_data = base_string.encode('utf-8')
    digest = hashlib.md5(bytes_data).hexdigest().upper()
    
    return f"ARJAN-{digest[:4]}-{digest[4:8]}"

def save_to_firebase(school_code, activation_code, user_name, user_phone, device_id):
    try:
        doc_ref = db.collection('tawassol').document(school_code.strip().upper())
        doc = doc_ref.get()
        
        clean_device = device_id.strip().upper()
        
        if doc.exists:
            # If school already exists, append new device to allowed devices list
            doc_ref.update({
                'allowedDevices': firestore.ArrayUnion([clean_device]),
                'updatedAt': firestore.SERVER_TIMESTAMP
            })
            print("\n[i] New device added to allowed list for this school.")
        else:
            # If first registration, set this device as Master Owner
            doc_ref.set({
                'activationCode': activation_code,
                'schoolCode': school_code.strip().upper(),
                'userName': user_name.strip(),
                'userPhone': user_phone.strip(),
                'boundPackage': PACKAGE_NAME,
                'ownerDeviceId': clean_device,         # First device ID with approval authority
                'allowedDevices': [clean_device],       # List of active allowed devices
                'pendingDevices': [],                   # Devices awaiting approval
                'isActive': True,
                'expiryDate': '2027-08-31',
                'createdAt': firestore.SERVER_TIMESTAMP,
                'updatedAt': firestore.SERVER_TIMESTAMP
            })
            print("\n[i] School registered successfully. Device set as (Master Owner).")
            
        return True
    except Exception as e:
        print(f"\n[!] Firebase Error: {e}")
        return False

def main():
    os.system('cls' if os.name == 'nt' else 'clear')
    print("==================================================")
    print("  TAWASSOL APP - AUTO FIREBASE MULTI-DEVICE GENERATOR")
    print("==================================================")
    print()
    
    school_code = input("1. Enter School Code (e.g. RHD): ").strip().upper()
    user_name   = input("2. Enter User/Teacher Name: ").strip()
    user_phone  = input("3. Enter Phone Number: ").strip()
    device_id   = input("4. Enter Device ID: ").strip()
    
    if not school_code or not user_name or not user_phone or not device_id:
        print("\n[!] Error: All fields are required to generate activation code!")
    else:
        code = generate_activation_code(school_code, user_name, user_phone, device_id)
        print("\n[⏳] Connecting to Firebase and updating database...")
        
        success = save_to_firebase(school_code, code, user_name, user_phone, device_id)
        
        if success:
            print("\n" + "="*50)
            print(f" SUCCESS! Activation Code: {code}")
            print(f" Bound to package: {PACKAGE_NAME}")
            print("="*50)
        else:
            print("\n[!] Failed to connect or save to Firebase database!")
    
    print("\nPress Enter to exit...")
    input()

if __name__ == "__main__":
    main()